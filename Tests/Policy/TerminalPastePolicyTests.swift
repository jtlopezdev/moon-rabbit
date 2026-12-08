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
}
