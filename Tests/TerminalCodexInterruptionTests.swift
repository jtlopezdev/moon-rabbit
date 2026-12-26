// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func sheetsResigningKeyAndChangingTabsCancelAReadBeforeItsSecondPage() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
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
        _ = try await pair.inspect(
            "Check", name: "Run 1", line: 9, item: "c1", text: "AssertionError: 7 != 25")
        #expect(pair.requests.count == 5 && receipt.frozen != nil)
        try pair.press("Done")
        try await pair.verifyInput()
    }
}

extension CodexPairFixture {
    func pauseCheck() async throws -> CodexVisit {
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

    func waitForCancellation(_ visit: CodexVisit) async throws {
        let review = try #require(target?.codex)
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
