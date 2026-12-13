import Testing

@testable import MoonRabbit

struct TerminalTabIndicatorTests {
    @Test func needsInputTakesPrecedenceOverResultReady() {
        #expect(terminalTabIndicator(needsInput: true, hasReadyResult: true) == .needsInput)
        #expect(terminalTabIndicator(needsInput: true, hasReadyResult: false) == .needsInput)
        #expect(terminalTabIndicator(needsInput: false, hasReadyResult: true) == .resultReady)
        #expect(terminalTabIndicator(needsInput: false, hasReadyResult: false) == nil)
    }

    @Test(arguments: [
        ([] as [TerminalTabIndicator?], nil as SplitDirection?, nil as String?),
        ([nil], nil, nil),
        ([.needsInput], nil, "Needs Input"),
        ([.resultReady, .resultReady], .right, "Result Ready"),
        ([.resultReady, .needsInput], .right, "Needs Input · Right pane"),
        ([.needsInput, .resultReady], .right, "Needs Input · Left pane"),
        ([nil, .needsInput], .right, "Needs Input · Right pane"),
        ([.needsInput, nil], .below, "Needs Input · Top pane"),
        ([nil, .needsInput], .below, "Needs Input · Bottom pane"),
        ([.needsInput, .needsInput], .right, "Needs Input · Both panes"),
        ([.needsInput, .needsInput], .below, "Needs Input · Both panes"),
    ])
    func badgeNamesOnlyThePanesWaitingForInput(
        panes: [TerminalTabIndicator?], split: SplitDirection?, expected: String?
    ) {
        let badge = terminalTabBadge(panes: panes, split: split, hasUnreadBell: false)
        #expect(badge?.label == expected)
    }

    @Test
    func statusMarksHaveDistinctFourteenPointSilhouettes() {
        let completed = TerminalBadgePixels.resultReady.rows
        let waiting = TerminalBadgePixels.needsInput.rows
        // The rabbit’s two ears reach the top. The sparkle’s rays cross at the center.
        #expect(waiting.first == "...##....##...")
        #expect(completed.contains("...#########.."))
        #expect(completed != waiting)
        for rows in [completed, waiting] {
            #expect(rows.count == 14)
            #expect(rows.joined().contains("#"))
            #expect(rows.joined().contains("."))
            #expect(rows.allSatisfy { $0.utf8.count == 14 && $0.allSatisfy { ".#".contains($0) } })
        }
    }
}
