// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func aFilePromiseCompletingDuringReviewExpiresOnlyTheDraftApproval() async throws {
        let split = try await pairedSplit()
        let target = try #require(split.recipient.targets.snapshot())
        let file = DeferredScreenshotPromiseFixture()
        let pane = split.destination
        try #require(pane.receiveDrop([.promise(file)], for: target))
        let draft = try split.ask()
        let confirm = try split.review()
        try split.checkUndisclosed()
        let path = try #require(file.destination).appending(path: "Screenshot.png").path
        try file.finishWriting()
        let drop = Data("\u{1b}[200~'\(path)' \u{1b}[201~".utf8)
        try await split.verifyReviewedPaste(drop, writes: 1)
        try #require(split.recipient.targets.snapshot() === target)
        try #require(confirm.accessibilityPerformPress())
        try #require(split.recipientWrites == 1 && draft.lastQueued == nil)
        try split.app.type(.x, in: pane)
        try await verifyPastedBytes(drop + Data([120]), at: split.bytes)
        try #require(split.clipboardUnchanged)
    }

    @Test
    func aReportedWheelExpiresApprovalAndCannotStandInForReturn() async throws {
        let home = try temporaryHome()
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        let plan = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let app = AppFixture(plan) { _ in session }.scoped()
        try await expectOutput("input-ready", in: session.terminal.string)
        session.receiveFrames("\u{1b}[?1049h\u{1b}[?1000;1006h")
        let insert = try #require(session.prepareSharedInsertion())
        session.wheel(.init(lines: 1, column: 0, row: 0))
        let report = Data("\u{1b}[<64;1;1M".utf8)
        let bytes = home.appending(path: "bytes")
        try await verifyPastedBytes(report, at: bytes)
        try #require(session.writer.isIdle)
        try #require(!insert("stale"))
        try #require(session.process.sendCount == 1)
        try await checkNextSubmission(session, app: app, report: report, bytes: bytes)
    }

    private func checkNextSubmission(
        _ session: PrismSession, app: AppFixture, report: Data, bytes: URL
    ) async throws {
        let fresh = try #require(session.prepareSharedInsertion())
        try #require(fresh("fresh"))
        var observed = [Bool]()
        session.afterDraft = { observed.append($0) }
        session.scroll(by: 1)
        #expect(observed.isEmpty)
        session.wheel(.init(lines: 1, column: 0, row: 0))
        let expected = report + Data("\u{1b}[200~fresh\u{1b}[201~".utf8) + report
        try await verifyPastedBytes(expected, at: bytes)
        try #require(observed == [false])
        try app.type(.enter, in: session.terminal)
        try await verifyPastedBytes(expected + Data([13]), at: bytes)
        #expect(observed == [false])
    }
}
