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
    func askAndStatusMarksHaveDistinctFourteenPointSilhouettes() {
        let completed = TerminalBadgePixels.resultReady.rows
        let waiting = TerminalBadgePixels.needsInput.rows
        let ask = TerminalBadgePixels.ask.rows
        #expect(Set([completed, waiting, ask]).count == 3)
        #expect(ask[3] == ".####....#####")
        #expect(ask[6] == "####..........")
        // The question bubble has two ears, a cutout hook and dot, and a left-hand tail.
        #expect(waiting.first == "..##......##..")
        #expect(
            waiting.dropFirst(4).starts(with: [
                ".####....####.", "####..##..####", "########..####", "#######..#####",
                "######..######",
            ]))
        #expect(waiting.contains(".#####..#####."))
        #expect(waiting.last == "..#...........")
        // A lined sheet projects above the open envelope's two corners.
        #expect(
            completed.dropFirst().starts(with: [
                "..##########..", "..##......##..", "..##########..",
            ]))
        #expect(completed.contains("#..########..#"))
        #expect(completed.contains("#####....#####"))
        for rows in [completed, waiting, ask] {
            #expect(rows.count == 14)
            #expect(rows.allSatisfy { $0.utf8.count == 14 && $0.allSatisfy { ".#".contains($0) } })
        }
    }
}
