import Testing

@testable import MoonRabbit

struct TerminalBellPolicyTests {
    @Test(arguments: [
        (
            false, true, true, TerminalPaneExposure.inactiveApplication,
            TerminalBellAction.markUnreadAndBounce
        ),
        (true, false, true, .inactiveTerminal, .markUnread),
        (true, true, false, .inactiveTerminal, .markUnread),
        (true, true, true, .viewed, .ignore),
    ])
    func exposureDeterminesOnlyTheFirstUnreadBellAction(
        app: Bool, window: Bool, pane: Bool, exposure: TerminalPaneExposure,
        action: TerminalBellAction
    ) {
        let actual = TerminalPaneExposure(
            applicationIsActive: app, windowIsKey: window, paneIsActive: pane)
        #expect(actual == exposure)
        #expect(TerminalBellAction.receive(in: actual, alreadyUnread: false) == action)
        #expect(TerminalBellAction.receive(in: actual, alreadyUnread: true) == .ignore)
    }

    @Test
    func programIndicatorsTakePrecedenceOverUnreadBells() {
        expectPolicy(
            terminalTabBadge,
            (([.needsInput], nil, true), .needsInput(source: nil)),
            (([.resultReady], nil, true), .resultReady),
            (([nil], nil, true), .bell), (([nil], nil, false), nil))
    }
}
