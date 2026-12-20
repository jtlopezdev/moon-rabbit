// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm
import Synchronization
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func prismRejectsClipboardRequestsQueuedBeforeExec() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let session = clipboardSession(board)
        let app = AppFixture(replacingClipboardReader) { _ in session }
        defer { app.close() }
        let window = try #require(session.terminal.window)
        try await waitFor("the first reader") { session.terminal.string.contains("ready") }
        let job = try #require(session.process.foregroundJob())
        let first = try #require(session.targets.snapshot())
        let before = board.changeCount
        session.dataReceived(slice: Array("\u{1b}]52;c;c3RhbGU=\u{7}\u{1b}]52;c;?\u{7}".utf8)[...])
        try #require(session.send([13]))
        try whileHoldingMainActor("exec before clipboard delivery") { !first.matches(job) }
        try #require(session.process.foregroundJob() == job)
        await drainTerminalCallbacks()
        #expect(board.changeCount == before)
        #expect(window.attachedSheet == nil)
        try #require(session.send([13]))
        try await waitFor("the new reader's write") { board.string(forType: .string) == "fresh" }
    }

    private var replacingClipboardReader: ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty -echo || exit 1
            printf ready
            IFS= read -r next || exit 2
            exec /bin/sh -c '
                IFS= read -r line || exit 3
                printf "\033]52;c;ZnJlc2g=\007"
                IFS= read -r done
            '
            """#)
    }

    @Test(arguments: [false, true])
    func prismRechecksTheRecipientAfterALazyPasteboardRead(revoke: Bool) async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let session = clipboardSession(board)
        let plan = shellFixture(
            #"""
            /bin/stty -echo || exit 1
            printf ready
            IFS= read -r line && printf 'got<%s>' "$line"
            IFS= read -r done
            """#)
        let app = AppFixture(plan) { _ in session }
        defer { app.close() }
        let window = try #require(session.terminal.window)
        try await waitFor("the paste reader") { session.terminal.string.contains("ready") }
        let owner = LazyPasteOwner(targets: revoke ? session.targets : nil)
        let item = NSPasteboardItem()
        try #require(item.setDataProvider(owner, forTypes: [.string]))
        try #require(board.writeObjects([item]))
        try #require(!owner.didRead)
        try pasteThroughMenu(in: window, app: app)
        try #require(owner.didRead)
        try #require(session.send([33, 13]))
        let expected = revoke ? "got<!>" : "got<pending!>"
        try await waitFor("only eligible input") { session.terminal.string.contains(expected) }
    }
}

private final class LazyPasteOwner: NSObject, NSPasteboardItemDataProvider {
    private let targets: TerminalInputTargets?
    private let requested = Mutex(false)
    var didRead: Bool { requested.withLock { $0 } }

    init(targets: TerminalInputTargets?) { self.targets = targets }

    func pasteboard(
        _ pasteboard: NSPasteboard?, item: NSPasteboardItem,
        provideDataForType type: NSPasteboard.PasteboardType
    ) {
        requested.withLock { $0 = true }
        targets?.invalidate()
        item.setString("pending", forType: type)
    }
}
