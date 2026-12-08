import Testing

@testable import MoonRabbit

struct TerminalClosePolicyTests {
    @Test(
        arguments: [
            (14, 14, TerminalForeground.shell),
            (14, 27, .job),
            (-1, 27, .unknown),
            (0, 27, .unknown),
            (14, nil, .unknown),
            (14, -1, .unknown),
            (14, 0, .unknown),
        ] as [(Int32, Int32?, TerminalForeground)])
    func classifiesProcessGroups(
        shellGroup: Int32, terminalGroup: Int32?, expected: TerminalForeground
    ) {
        #expect(
            TerminalClosePolicy.foreground(shellGroup: shellGroup, terminalGroup: terminalGroup)
                == expected)
    }

    @Test(arguments: [
        (TerminalForeground.inactive, false, false),
        (.inactive, true, false),
        (.shell, false, false),
        (.shell, true, true),
        (.job, false, true),
        (.unknown, false, true),
    ])
    func protectsLiveWork(foreground: TerminalForeground, needsInput: Bool, expected: Bool) {
        #expect(
            TerminalClosePolicy.requiresConfirmation(foreground: foreground, needsInput: needsInput)
                == expected)
    }

    @Test(arguments: [
        (nil, false, 0, TerminalQuitDecision.proceed),
        (nil, false, 1, .confirm(1)),
        (nil, false, 2, .confirm(2)),
        (TerminalClosePrompt.quit(1), false, 0, .wait),
        (.close, false, 1, .cancel),
        (.closePane, false, 1, .cancel),
        (.closeTab, true, 1, .wait),
    ])
    func decidesWhetherQuitCanStart(
        prompt: TerminalClosePrompt?, isWaiting: Bool, count: Int, expected: TerminalQuitDecision
    ) {
        #expect(
            TerminalClosePolicy.quit(
                pending: prompt, isWaiting: isWaiting, protectedSessions: count) == expected)
    }
}
