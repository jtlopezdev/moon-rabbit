import Testing

@testable import MoonRabbit

struct TerminalTabShortcutTests {
    @Test(arguments: [
        (1, 2, 0 as Int?), (2, 2, 1), (8, 12, 7), (9, 2, 1), (9, 9, 8), (9, 12, 11),
        (1, 0, nil), (9, 1, nil), (0, 2, nil), (-1, 2, nil),
        (3, 2, nil), (8, 7, nil), (10, 12, nil),
    ])
    func resolvesOnlyAvailableNumberedAndLastTabs(digit: Int, count: Int, index: Int?) {
        #expect(TerminalTabShortcut.index(for: digit, tabCount: count) == index)
    }
}
