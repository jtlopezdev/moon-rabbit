// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    // The menu case sends a printable byte and closes the whole session twice.
    // The direct disconnect leaves the shell running and sends EOF only to the client.
    @Test(arguments: [(true, UInt8(120)), (false, UInt8(4))])
    func disconnectedServerFollowsItsPane(menu: Bool, input: UInt8) async throws {
        let pair = try makeCodexPair()
        try await pair.pair()
        let pane = try #require(pair.target?.pane)
        let client = try #require(pair.client)
        let server = try #require(pane.codexServer)
        let peer = try pair.checkIsolatedServer(server)
        let socket = server.endpoint.path
        let review = try #require(pair.target?.evidence)
        try pair.disconnect(usingMenu: menu)
        try #require(pair.target == nil && client.isRunning && server.running)
        try #require(!review.isCurrent)
        try #require(client.send([input]))
        if menu { try await pair.closeAfterInput(input) }
        try await eventually(server.reaped() && (menu || !client.isRunning))
        #expect(!server.running && !client.isRunning)
        #expect(!FileManager.default.fileExists(atPath: peer.path))
        #expect(!FileManager.default.fileExists(atPath: socket))
        if !menu {
            try #require(pane.codexServer == nil)
            #expect(pair.human.isRunning && pair.human.process.sendCount == 0)
            #expect(pair.fixture.board.changeCount == pair.initialChanges)
        }
    }

    @Test
    func cancellingTheSheetStartsNothingAndMissingCodexLeavesTheShellUsable() async throws {
        let pair = try makeCodexPair()
        let sheet = try await pair.offer()
        try #require(alertButton("Cancel", in: sheet)).performClick(nil)
        try await waitFor("consent dismissed") { pair.window.attachedSheet == nil }
        #expect(pair.controller.draftPairing?.launching == nil)
        #expect(pair.target == nil && pair.trace.isEmpty)
        pair.app.delegate.codexInstallation = { nil }
        let unavailable = try await pair.offer()
        #expect(textValues(in: unavailable).joined().contains("Can’t find the Codex CLI"))
        try #require(alertButton("OK", in: unavailable)).performClick(nil)
        try await waitFor("missing CLI explained") { pair.window.attachedSheet == nil }
        #expect(pair.controller.terminalPanes.count == 1)
        #expect(pair.human.isRunning && pair.human.process.sendCount == 0)
        #expect(pair.fixture.board.changeCount == pair.initialChanges)
    }

    @Test(arguments: [1, 15])
    func editedPastesKeepTheEarlierGrant(abandoned: Int) async throws {
        let (pair, draft, first) = try await submittedFailure()
        for number in 2...(abandoned + 1) {
            try await pair.paste(draft, "Again?")
            let pending = try #require(pair.panel?.checkedPaste)
            try await pair.changeBeforeReturn(turn: number)
            try #require(pending.codexGrant == nil && pair.requests.isEmpty)
            try #require(pair.panel?.checkedPaste === first)
        }
        if abandoned == 1 {
            try pair.verifyEarlierCheck(first, draft)
            try await pair.verifyLastPaste(of: draft)
            try await pair.inspect(.firstRun, .failure)
            try #require(Set(pair.requests) == ["turn-01"])
            try pair.press("Done")
            try #require(pair.window.firstResponder === pair.client?.terminal)
        } else {
            try await pair.paste(draft, "One more?")
            try await pair.submit()
            let last = try #require(pair.panel?.checkedPaste)
            try #require(last.codexGrant?.turn == "turn-17")
            let scope = try #require(pair.target?.evidence?.scope(through: last))
            #expect(scope.map(\.name) == [first.name, "Run 17"])
            #expect(pair.requests.isEmpty)
        }
        try await pair.verifyInput()
    }

    @Test
    func editingBeforeReturnAndClosingWhileLoadingCannotAuthorizeANewRequest() async throws {
        let (pair, draft) = try await codexDraft()
        try await pair.paste(draft, "First?")
        let prior = try #require(pair.panel?.checkedPaste)
        try await pair.changeBeforeReturn()
        #expect(prior.codexGrant == nil && pair.requests.isEmpty)
        #expect(
            prior.button?.isEnabled == false
                && prior.button?.toolTip?.contains("No matching") == true)
        try await pair.turn(2, draft, "Second?", .failure("Run 2 `AssertionError: 7 != 25`"))
        let active = try #require(pair.panel?.checkedPaste)
        #expect(active.codexGrant?.turn == "turn-02")
        try await pair.closeDuringFirstPage(draft, receipt: active)
        try await pair.verifyInput()
    }
}

extension CodexPairFixture {
    func disconnect(usingMenu: Bool) throws {
        guard usingMenu else {
            controller.draftPairing?.disconnect()
            return
        }
        try fixture.windowMenu().choose(TerminalDraftMenu.disconnectTitle)
    }

    func closeAfterInput(_ input: UInt8) async throws {
        try await waitFor("continued direct input in the disconnected client") {
            (try? Data(contentsOf: self.home.appending(path: "bytes"))) == Data([input])
        }
        controller.closeSession()
        controller.closeSession()
    }

    func checkIsolatedServer(_ server: CodexServer) throws -> URL {
        let owner = try String(contentsOf: home.appending(path: "server-pid"), encoding: .utf8)
        try #require(owner == String(server.endpoint.server))
        let peer = URL(fileURLWithPath: server.endpoint.path).deletingLastPathComponent()
        let mode = try FileManager.default.attributesOfItem(atPath: peer.path)[.posixPermissions]
        try #require(mode as? Int == 0o700)
        return peer
    }

    func verifyEarlierCheck(_ first: EvidenceReceipt, _ draft: TerminalSelectionSharing) throws {
        let check = try #require(first.button)
        window.contentView?.layoutSubtreeIfNeeded()
        try #require(check.isEnabled && check.accessibilityLabel() == "Check Run 1")
        try #require(check.title == "Check Run 1" && check.frame.width >= check.fittingSize.width)
        try #require(check.accessibilityHelp()?.contains("last paste") == true)
        try #require(panel?.collapsedTitle == "Run 2" && draft.lastQueued?.run == 2)
    }

    func changeBeforeReturn(turn: Int = 1) async throws {
        let cli = try #require(client)
        try app.type(.x, .enter, in: cli.terminal)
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
