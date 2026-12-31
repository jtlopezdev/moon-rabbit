// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func nextToAMissingQuoteCannotJumpBackToASlowerRun() async throws {
        let (pair, draft, earlier) = try await submittedFailure()
        try await pair.turn(
            2, draft, "Summarize.",
            .init([], "Run 1 `AssertionError: 7 != 25`\nYour lines `missing`"))
        let paused = pair.home.appending(path: "pause-turn-01")
        try Data().write(to: paused)
        try pair.press("Check")
        let visit = try #require(pair.panel?.visit)
        try await waitFor("earlier execution still in flight") { pair.requests.count == 2 }
        try pair.press("Next")
        try #require(visit.reader?.textView.string.hasPrefix("No matching line") == true)
        try await pair.drainSkippedRequest(paused)
        #expect(earlier.frozen == nil && visit.displayed == nil)
        #expect(visit.reader?.textView.string.hasPrefix("No matching line") == true)
        #expect(visit.reader?.textView === pair.window.firstResponder)
        try pair.press("Done")
        #expect(pair.window.firstResponder === pair.client?.terminal)
        try await pair.verifyInput()
    }

    @Test
    func sheetsResigningKeyAndChangingTabsCancelAReadBeforeItsSecondPage() async throws {
        let pair = try makeCodexPair()
        let tab = try await openProgramBadgeTestTab(from: pair.window, in: pair.app)
        let other = try #require(tab.window)
        try await waitFor("the second shell") { tab.prism.string.contains("live> ") }
        try await pair.app.selectOtherNativeTab(pair.window)
        try await pair.pair()
        let draft = try pair.ask()
        let receipt = try await pair.offerFailure(draft)
        try await pair.interruptWithSheet()
        let losingKey = try await pair.pauseCheck()
        pair.controller.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        try await pair.waitForCancellation(losingKey)
        let hidden = try await pair.pauseCheck()
        try await pair.app.selectOtherNativeTab(other)
        try await pair.waitForCancellation(hidden)
        try #require(receipt.frozen == nil && pair.requests.count == 3)
        try await pair.app.selectOtherNativeTab(pair.window)
        try await pair.inspect(.check, .failure)
        #expect(pair.requests.count == 5 && receipt.frozen != nil)
        try await pair.finishCheck()
    }
}

extension CodexPairFixture {
    func drainSkippedRequest(_ marker: URL) async throws {
        let review = try #require(target?.codexClient)
        try FileManager.default.removeItem(at: marker)
        // One serial peer. The header request waits until the interrupted read drains.
        let last = try await review.history.previous(allowing: review.loaded)
        try #require(last == "turn-02")
        #expect(requests == ["turn-02", "turn-01"])
    }

    func pauseCheck() async throws -> EvidenceVisit {
        let count = requests.count
        try Data().write(to: home.appending(path: "pause"))
        try press("Check")
        let visit = try #require(panel?.visit)
        try await waitFor("the first page before interruption") { self.requests.count > count }
        return visit
    }

    func interruptWithSheet() async throws {
        let visit = try await pauseCheck()
        let sheet = NSWindow()
        window.beginSheet(sheet, completionHandler: nil)
        try #require(window.attachedSheet === sheet)
        try await waitForCancellation(visit)
        try #require(window.attachedSheet === sheet)
        window.endSheet(sheet)
        try await waitFor("the sheet to detach") { self.window.attachedSheet == nil }
        try #require(window.firstResponder === client?.terminal)
    }

    func waitForCancellation(_ visit: EvidenceVisit) async throws {
        let review = try #require(target?.codexClient)
        try #require(!visit.isCurrent && panel?.visit == nil)
        let count = requests.count
        try FileManager.default.removeItem(at: home.appending(path: "pause"))
        // One serial peer. A later header response means the paused request drained.
        let last = try await review.history.previous(allowing: review.loaded)
        try #require(last == "turn-01")
        #expect(visit.results.isEmpty && visit.displayed == nil)
        #expect(visit.reader == nil && requests.count == count)
        try await verifyInput()
    }
}
