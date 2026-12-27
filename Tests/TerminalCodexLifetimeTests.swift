// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func theServerAndItsDirectoryHaveThePaneLifetimeRatherThanThePairLifetime() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        try await pair.pair()
        let server = try #require(pair.target?.pane?.codexServer)
        let peer = try pair.checkIsolatedServer(server)
        let review = try #require(pair.target?.evidence)
        let client = try #require(pair.client)
        let menu = try pair.fixture.windowMenu()
        let item = try #require(menu.item(withTitle: TerminalDraftMenu.disconnectTitle))
        menu.performActionForItem(at: menu.index(of: item))
        try #require(server.running && client.isRunning && pair.target == nil)
        try #require(!review.isCurrent)
        try #require(client.send([120]))
        try await waitFor("continued direct input in the disconnected client") {
            (try? Data(contentsOf: pair.home.appending(path: "bytes"))) == Data([120])
        }
        pair.controller.closeSession()
        pair.controller.closeSession()
        try await waitFor("the private server to exit and release its directory") {
            server.reaped()
        }
        #expect(!FileManager.default.fileExists(atPath: peer.path))
        #expect(!server.running && !client.isRunning)
    }

    @Test
    func aDisconnectedClientReleasesItsServerOnExitWhileTheShellKeepsRunning() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        try await pair.pair()
        let pane = try #require(pair.target?.pane)
        let process = try #require(pair.client)
        let server = try #require(pane.codexServer)
        let socket = server.endpoint.path
        pair.controller.draftPairing?.disconnect()
        try #require(pair.target == nil && process.isRunning && server.running)
        try #require(process.send([4]))
        try await waitFor("the client and its private server to exit") {
            !process.isRunning && server.reaped()
        }
        try #require(pane.codexServer == nil && !server.running)
        #expect(!FileManager.default.fileExists(atPath: socket))
        #expect(pair.human.isRunning && pair.human.process.sendCount == 0)
        #expect(pair.fixture.board.changeCount == pair.initialChanges)
    }

    @Test
    func cancellingTheSheetStartsNothingAndMissingCodexLeavesTheShellUsable() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        let sheet = try await pair.offer()
        let cancel = try #require(alertButton("Cancel", in: sheet))
        cancel.performClick(nil)
        try await waitFor("consent dismissed") { pair.window.attachedSheet == nil }
        #expect(pair.controller.draftPairing?.launching == nil)
        #expect(pair.target == nil && pair.trace.isEmpty)
        pair.app.delegate.codexInstallation = { nil }
        let unavailable = try await pair.offer()
        #expect(textValues(in: unavailable).joined().contains("Can’t find the Codex CLI"))
        let ok = try #require(alertButton("OK", in: unavailable))
        ok.performClick(nil)
        try await waitFor("missing CLI explained") { pair.window.attachedSheet == nil }
        #expect(pair.controller.terminalPanes.count == 1)
        #expect(pair.human.isRunning && pair.human.process.sendCount == 0)
        #expect(pair.fixture.board.changeCount == pair.initialChanges)
    }

    @Test
    func editingANewerPasteLeavesTheNamedPriorResultAndTheActualLastPaste() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        try await pair.pair()
        let draft = try pair.ask()
        let first = try await pair.offerFailure(draft)
        try await pair.paste(draft, "Again?")
        let second = try #require(pair.panel?.checkedPaste)
        try await pair.changeBeforeReturn(turn: 2)
        try #require(second.codexGrant == nil && pair.requests.isEmpty)
        try #require(pair.panel?.checkedPaste === first)
        let check = try #require(first.button)
        pair.window.contentView?.layoutSubtreeIfNeeded()
        try #require(check.isEnabled && check.accessibilityLabel() == "Check Run 1")
        try #require(check.title == "Check Run 1" && check.frame.width >= check.fittingSize.width)
        try #require(check.accessibilityHelp()?.contains("last paste") == true)
        try #require(pair.panel?.collapsedTitle == "Run 2")
        try #require(draft.lastQueued?.run == 2)
        try await pair.verifyLastPaste(of: draft)
        _ = try await pair.inspect(
            "Check Run 1", name: "Run 1", line: 9, item: "c1", text: "AssertionError: 7 != 25")
        try #require(Set(pair.requests) == ["turn-01"])
        try pair.press("Done")
        try #require(pair.window.firstResponder === pair.client?.terminal)
        try await pair.verifyInput()
    }

    @Test
    func abandonedPastesDoNotConsumeTheSixteenAuthorizedResults() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        try await pair.pair()
        let draft = try pair.ask()
        let first = try await pair.offerFailure(draft)
        for number in 2...16 {
            try await pair.paste(draft, "Again?")
            try await pair.changeBeforeReturn(turn: number)
        }
        try #require(pair.requests.isEmpty)
        try await pair.paste(draft, "One more?")
        try await pair.submit()
        let last = try #require(pair.panel?.checkedPaste)
        try #require(last.codexGrant?.turn == "turn-17")
        let scope = try #require(pair.target?.evidence?.scope(through: last))
        #expect(scope.map(\.name) == [first.name, "Run 17"])
        #expect(pair.requests.isEmpty)
        try await pair.verifyInput()
    }

    @Test
    func editingBeforeReturnAndClosingWhileLoadingCannotAuthorizeANewRequest() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        try await pair.pair()
        let draft = try pair.ask()
        try await pair.paste(draft, "First?")
        let prior = try #require(pair.panel?.checkedPaste)
        try await pair.changeBeforeReturn()
        #expect(prior.codexGrant == nil && pair.requests.isEmpty)
        #expect(
            prior.button?.isEnabled == false
                && prior.button?.toolTip?.contains("No matching") == true)
        let commands = try CodexReply.recorded("repeatedFailure")[0].executions
        try pair.reply(2, commands, "Run 2 \u{60}AssertionError: 7 != 25\u{60}")
        try await pair.paste(draft, "Second?")
        try await pair.submit()
        let active = try #require(pair.panel?.checkedPaste)
        #expect(active.codexGrant?.turn == "turn-02")
        try await pair.closeDuringFirstPage(draft, receipt: active)
        try await pair.verifyInput()
    }
}

extension CodexPairFixture {
    func checkIsolatedServer(_ server: CodexServer) throws -> URL {
        let owner = try String(contentsOf: home.appending(path: "server-pid"), encoding: .utf8)
        try #require(owner == String(server.endpoint.server))
        let peer = URL(fileURLWithPath: server.endpoint.path).deletingLastPathComponent()
        let mode = try FileManager.default.attributesOfItem(atPath: peer.path)[.posixPermissions]
        try #require(mode as? Int == 0o700)
        return peer
    }

    func changeBeforeReturn(turn: Int = 1) async throws {
        let cli = try #require(client)
        try app.type("x", keyCode: UInt16(kVK_ANSI_X), in: cli.terminal)
        try app.type("\r", keyCode: UInt16(kVK_Return), in: cli.terminal)
        expected.append(contentsOf: [120, 13])
        writes += 2
        try await verifyInput()
        let name = String(format: "turn-%02d", turn)
        try await waitFor("the edited ordinary turn") {
            FileManager.default.fileExists(atPath: self.home.appending(path: name).path)
        }
    }

    func closeDuringFirstPage(_ draft: TerminalSelectionSharing, receipt: EvidenceReceipt)
        async throws
    {
        let pause = home.appending(path: "pause")
        try Data().write(to: pause)
        try press("Check")
        let visit = try #require(panel?.visit)
        try await waitFor("arrival at the first page") { self.requests == ["turn-02"] }
        let review = try #require(target?.evidence)
        draft.reader?.close()
        try #require(panel == nil)
        try #require(!visit.isCurrent && review.scope(through: receipt).isEmpty)
        try FileManager.default.removeItem(at: pause)
        let codex = try #require(target?.codexClient)
        let after = try await codex.history.previous(allowing: codex.loaded)
        #expect(after == "turn-02")
        #expect(requests == ["turn-02"])
        #expect(visit.results.isEmpty && receipt.frozen == nil)
        #expect(window.firstResponder === client?.terminal)
    }
}
