import Testing

@testable import MoonRabbit

struct TerminalFontTests {
    @Test
    func fontNameDistinguishesTheSystemChoiceFromANamedFamily() {
        #expect(TerminalFontChoice.system.title == "System Monospace")
        #expect(TerminalFontChoice(family: "Menlo").title == "Menlo")
    }

    @Test(arguments: [
        (TerminalTextZoom.increase, 13, 14),
        (.increase, 32, 32),
        (.decrease, 13, 12),
        (.decrease, 9, 9),
        (.reset, 32, 13),
        (.reset, 9, 13),
    ])
    func calculatesTheNextTextSize(_ zoom: TerminalTextZoom, current: Int, expected: Int) {
        #expect(zoom.size(after: current) == expected)
    }
}
