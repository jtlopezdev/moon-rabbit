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
        #expect(
            terminalTabBadge(panes: [.needsInput], split: nil, hasUnreadBell: true)
                == .needsInput(source: nil))
        #expect(
            terminalTabBadge(panes: [.resultReady], split: nil, hasUnreadBell: true) == .resultReady
        )
        #expect(terminalTabBadge(panes: [nil], split: nil, hasUnreadBell: true) == .bell)
        #expect(terminalTabBadge(panes: [nil], split: nil, hasUnreadBell: false) == nil)
    }
}
