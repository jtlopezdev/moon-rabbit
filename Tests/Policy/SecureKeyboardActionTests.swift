import Testing

@testable import MoonRabbit

struct SecureKeyboardActionTests {
    @Test(arguments: [
        (false, false, false, nil as SecureKeyboardAction?),
        (false, true, false, nil),
        (true, false, false, nil),
        (true, true, false, .enable),
        (false, false, true, .disable),
        (false, true, true, .disable),
        (true, false, true, .disable),
        (true, true, true, nil),
    ])
    func policyBalancesTheHold(
        requested: Bool, eligible: Bool, held: Bool, expected: SecureKeyboardAction?
    ) {
        #expect(
            SecureKeyboardAction.reconcile(requested: requested, eligible: eligible, held: held)
                == expected)
    }
}
