import Testing

@testable import MoonRabbit

struct TerminalTabIndicatorTests {
    @Test func needsInputTakesPrecedenceOverUnreadOutput() {
        #expect(terminalTabIndicator(needsInput: true, hasUnreadOutput: true) == .needsInput)
        #expect(terminalTabIndicator(needsInput: true, hasUnreadOutput: false) == .needsInput)
        #expect(terminalTabIndicator(needsInput: false, hasUnreadOutput: true) == .unread)
        #expect(terminalTabIndicator(needsInput: false, hasUnreadOutput: false) == nil)
    }

    @Test(arguments: TerminalTheme.allCases)
    func eachThemeHasTwoDifferentFourteenPointMarks(_ theme: TerminalTheme) {
        let unread = theme.unreadPixels.rows
        let waiting = theme.needsInputPixels.rows
        #expect(unread != waiting)
        for rows in [unread, waiting] {
            #expect(rows.count == 14)
            #expect(rows.allSatisfy { $0.utf8.count == 14 && $0.allSatisfy { ".#".contains($0) } })
        }
    }
}
