// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Synchronization

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func cursorReplyCanPrecedeDeliveryOfTheClipboardRequest() async throws {
        let home = try temporaryHome()
        try Data().write(to: home.appending(path: "replace"))
        let board = privatePasteboard()
        let before = board.changeCount
        let session = clipboardReader(board, running: clipboardProbe(.replacedReader, in: home))
        let window = try #require(session.terminal.window)
        try whileHoldingMainActor("exec after the automatic cursor reply") {
            FileManager.default.fileExists(atPath: home.appending(path: "replaced").path)
        }
        try await session.terminal.waitForText("replacement-ok", for: "output from the new reader")
        await drainTerminalCallbacks()
        #expect(window.attachedSheet == nil && board.changeCount == before)
        #expect(session.process.sendCount == 1 && session.process.total == 6)
    }

    @Test
    func prismRejectsClipboardRequestsQueuedBeforeExec() async throws {
        let board = privatePasteboard()
        let session = clipboardReader(board, running: replacingClipboardReader)
        let window = try #require(session.terminal.window)
        try await session.terminal.waitForText("ready", for: "the first reader")
        let job = try #require(session.process.foregroundJob())
        let first = try #require(session.targets.snapshot())
        let before = board.changeCount
        session.receive("\u{1b}]52;c;c3RhbGU=\u{7}\u{1b}]52;c;?\u{7}")
        try #require(session.send([13]))
        try whileHoldingMainActor("exec before clipboard delivery") { !first.matches(job) }
        try #require(session.process.foregroundJob() == job)
        await drainTerminalCallbacks()
        #expect(board.changeCount == before)
        #expect(window.attachedSheet == nil)
        try #require(session.send([13]))
        try await waitFor("the new reader's write") { board.string(forType: .string) == "fresh" }
    }

    @Test(arguments: [false, true])
    func prismRechecksTheRecipientAfterALazyPasteboardRead(revoke: Bool) async throws {
        let board = privatePasteboard()
        let session = clipboardSession(board)
        let plan = shellFixture(
            #"""
            /bin/stty -echo || exit 1
            printf ready
            IFS= read -r line && printf 'got<%s>' "$line"
            IFS= read -r done
            """#)
        let app = AppFixture(plan) { _ in session }.scoped()
        let window = try #require(session.terminal.window)
        try await session.terminal.waitForText("ready", for: "the paste reader")
        let owner = LazyPasteOwner(targets: revoke ? session.targets : nil)
        let item = NSPasteboardItem()
        try #require(item.setDataProvider(owner, forTypes: [.string]))
        try #require(board.writeObjects([item]))
        try #require(!owner.didRead)
        try app.pasteThroughMenu(in: window)
        try #require(owner.didRead)
        try #require(session.send([33, 13]))
        let expected = revoke ? "got<!>" : "got<pending!>"
        try await session.terminal.waitForText(expected, for: "only eligible input")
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

private let replacingClipboardReader = shellFixture(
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
