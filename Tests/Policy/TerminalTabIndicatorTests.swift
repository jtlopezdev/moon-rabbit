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
        ([] as [TerminalTabIndicator], nil as TerminalTabIndicator?),
        ([.needsInput], .needsInput),
        ([.resultReady, .resultReady], .resultReady),
        ([.resultReady, .needsInput], .needsInput),
        ([.needsInput, .resultReady], .needsInput),
    ])
    func choosesAStatusAcrossPanes(
        panes: [TerminalTabIndicator], expected: TerminalTabIndicator?
    ) {
        #expect(TerminalTabIndicator.across(panes) == expected)
    }

    @Test(arguments: TerminalTheme.allCases)
    func eachThemeHasTwoDifferentFourteenPointMarks(_ theme: TerminalTheme) {
        let completed = theme.resultReadyPixels.rows
        let waiting = theme.needsInputPixels.rows
        #expect(completed != waiting)
        for rows in [completed, waiting] {
            #expect(rows.count == 14)
            #expect(rows.allSatisfy { $0.utf8.count == 14 && $0.allSatisfy { ".#".contains($0) } })
        }
    }
}
