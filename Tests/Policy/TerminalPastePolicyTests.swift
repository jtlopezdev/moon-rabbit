import Testing

@testable import MoonRabbit

struct TerminalPastePolicyTests {
    @Test(arguments: [
        ("", false),
        ("plain text", false),
        ("one\ntwo", false),
        ("one\rtwo", true),
        ("one\r\ntwo", true),
        ("café 🐇\r", true),
    ])
    func addsApprovalForCarriageReturnsOnlyInOrdinaryMode(text: String, needsApproval: Bool) {
        let requirements = TerminalPastePolicy.additionalApproval(for: text)
        #expect(requirements.unbracketed == needsApproval)
        #expect(!requirements.bracketed)
    }

    @Test(arguments: ["", "x\u{1b}[201~", "x\u{7f}", "\u{85}", "\u{0}", "x\u{3}"])
    func rejectsUnexpectedControlsBeforeFraming(_ text: String) {
        for bracketed in [false, true] {
            #expect(TerminalPastePolicy.prepare(text, bracketed: bracketed, controls: []) == nil)
        }
    }

    @Test
    func onlyUnbracketedLineBreaksBecomeApprovedReturns() throws {
        let text = "one\ntwo\rthree\r\n\tfour 🐇"
        let ordinary = try #require(
            TerminalPastePolicy.prepare(text, bracketed: false, controls: []))
        #expect(ordinary.needsApproval)
        #expect(ordinary.bytes == Array("one\rtwo\rthree\r\tfour 🐇".utf8))
        let bracketed = try #require(
            TerminalPastePolicy.prepare(text, bracketed: true, controls: []))
        #expect(!bracketed.needsApproval)
        #expect(bracketed.bytes == Array("\u{1b}[200~\(text)\u{1b}[201~".utf8))
        let plain = try #require(
            TerminalPastePolicy.prepare("plain", bracketed: false, controls: [13]))
        #expect(!plain.needsApproval)
        #expect(plain.bytes == Array("plain".utf8))
        #expect(TerminalPastePolicy.prepare("x\n", bracketed: false, controls: [13]) == nil)
        #expect(TerminalPastePolicy.prepare("x\t", bracketed: true, controls: [9]) == nil)
    }
}
