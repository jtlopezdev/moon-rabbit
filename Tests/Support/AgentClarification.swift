// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit

extension SharingRerun {
    /// The second turn is ordinary typing after Escape. The new fact comes
    /// from the person. Only the retry observation is supported by run A.
    func answerTimeout(in pane: PrismTerminalView, writes: AgentSmokeWrites) async throws {
        let window = try #require(pane.window as? TerminalWindow)
        try verifyReadings()
        if let panel = later.sidebar?.panel {
            try #require(panel.sidebar.current === later && panel.approval == nil)
        }
        await drainTerminalCallbacks()
        try #require(window.firstResponder === pane && writes.input.isEmpty)
        try await typeTimeout(in: pane, writes: writes)
        let token = "(\(queued.excerpt.id):2)."
        let observation = "Earlier retry \(token)"
        try await waitForConclusion(in: pane, observation: observation)
        try #require(writes.input.flatMap { $0 } == Array("timeout 12s\r".utf8))
        writes.begin(pane.smokeSession)
        try verifyReadings()
        try await checkEarlierRetry(in: pane, token: token, observation: observation)
        try verifyReadings()
        try #require(writes.input.isEmpty)
    }

    private func waitForConclusion(in pane: PrismTerminalView, observation: String) async throws {
        // Codex can present the entire reply while still working, then move
        // it when the footer settles. Select once at the completed location.
        var previous: NSRange?
        try await waitFor("the completed second reply at a stable location") {
            guard pane.sessionStatuses.contains(where: { $0.state == .done }),
                pane.string.contains("You supplied a 12s timeout."),
                pane.string.contains("The cause is still unclear."),
                pane.displayedRevision == pane.smokeSession.liveRevision
            else {
                previous = nil
                return false
            }
            let range = (pane.string as NSString).range(of: observation, options: .backwards)
            defer { previous = range }
            return range.location != NSNotFound && range == previous
        }
    }

    private func typeTimeout(in pane: PrismTerminalView, writes: AgentSmokeWrites) async throws {
        let keys = [
            kVK_ANSI_T, kVK_ANSI_I, kVK_ANSI_M, kVK_ANSI_E, kVK_ANSI_O, kVK_ANSI_U,
            kVK_ANSI_T, kVK_Space, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_S,
        ]
        let fact = "timeout 12s"
        for (character, code) in zip(fact, keys) {
            try #require(pane.window?.firstResponder === pane)
            try app.type(String(character), keyCode: UInt16(code), in: pane)
        }
        try await waitFor("the unsubmitted timeout in the original composer") {
            pane.string.contains(fact)
        }
        try #require(writes.input.flatMap { $0 } == Array(fact.utf8))
        try #require(!pane.string.contains("You supplied a 12s timeout."))
        try #require(pane.window?.firstResponder === pane)
        try app.type("\r", keyCode: UInt16(kVK_Return), in: pane)
    }

    private func checkEarlierRetry(in pane: PrismTerminalView, token: String, observation: String)
        async throws
    {
        let window = try #require(pane.window as? TerminalWindow)
        let text = pane.string as NSString
        let reply = text.range(of: observation, options: .backwards)
        try #require(reply.location != NSNotFound)
        pane.setSelectedRange(text.range(of: token, options: [], range: reply))
        try app.pressSelectionButton("Show line 2", in: window)
        try #require(first.hostWindow?.firstResponder === first.textView)
        try #require(first.textView.accessibilitySelectedText() == "retry later")
        await drainTerminalCallbacks()
        _ = try visibleText("You supplied a 12s timeout.", in: pane)
        _ = try visibleText(observation, in: pane)
        _ = try visibleText("The cause is still unclear.", in: pane)
        try app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: first.textView)
        try #require(window.firstResponder === pane)
    }
}
