import Testing

@testable import MoonRabbit

struct SecureKeyboardActionTests {
    @Test(arguments: [
        (false, false, true, SecureKeyboardState.off),
        (true, true, false, .on),
        (false, true, false, .pending),
        (true, false, false, .pending),
    ])
    func menuRepresentsBothTheUserRequestAndSystemHold(
        requested: Bool, held: Bool, toggled: Bool, state: SecureKeyboardState
    ) {
        let snapshot = SecureKeyboardState(requested: requested, held: held)
        #expect(snapshot == state)
        #expect(snapshot.requestedAfterToggle == toggled)
    }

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
