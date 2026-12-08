import Testing

@testable import MoonRabbit

struct TerminalTabShortcutTests {
    @Test(arguments: [
        (1, 2, 0), (2, 2, 1), (8, 12, 7), (9, 2, 1), (9, 9, 8), (9, 12, 11),
    ])
    func resolvesNumberedAndLastTabPositions(_ example: (digit: Int, count: Int, index: Int)) {
        #expect(
            TerminalTabShortcut.index(for: example.digit, tabCount: example.count) == example.index)
    }

    @Test(arguments: [
        (1, 0), (9, 1), (0, 2), (-1, 2), (3, 2), (8, 7), (10, 12),
    ])
    func rejectsUnavailableShortcuts(_ example: (digit: Int, count: Int)) {
        #expect(TerminalTabShortcut.index(for: example.digit, tabCount: example.count) == nil)
    }
}
