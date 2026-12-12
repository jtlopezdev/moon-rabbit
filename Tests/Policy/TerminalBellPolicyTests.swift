import Testing

@testable import MoonRabbit

struct TerminalBellPolicyTests {
    @Test(arguments: [
        (false, true, true, TerminalPaneExposure.inactiveApplication),
        (true, false, true, .inactiveTerminal),
        (true, true, false, .inactiveTerminal),
        (true, true, true, .viewed),
    ])
    func terminalExposure(
        _ example: (app: Bool, window: Bool, pane: Bool, exposure: TerminalPaneExposure)
    ) {
        #expect(
            TerminalPaneExposure(
                applicationIsActive: example.app, windowIsKey: example.window,
                paneIsActive: example.pane) == example.exposure)
    }

    @Test(arguments: [
        (TerminalPaneExposure.inactiveApplication, false, TerminalBellAction.markUnreadAndBounce),
        (.inactiveTerminal, false, .markUnread),
        (.viewed, false, .ignore),
        (.inactiveApplication, true, .ignore),
        (.inactiveTerminal, true, .ignore),
        (.viewed, true, .ignore),
    ])
    func bellOnlyRequestsAttentionWhenItFirstBecomesUnread(
        _ example: (exposure: TerminalPaneExposure, alreadyUnread: Bool, action: TerminalBellAction)
    ) {
        #expect(
            TerminalBellAction.receive(in: example.exposure, alreadyUnread: example.alreadyUnread)
                == example.action)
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
