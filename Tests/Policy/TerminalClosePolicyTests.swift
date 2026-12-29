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
        (TerminalCloseActivity(foreground: .inactive), false, false),
        (.init(foreground: .shell), false, true),
        (.init(foreground: .shell, shellReplaced: true), true, true),
        (.init(foreground: .shell, stoppedGroups: [7]), true, true),
        (.init(foreground: .shell, shellReplaced: true, stoppedGroups: [7]), true, true),
        (.init(foreground: .job), true, true),
        (.init(foreground: .unknown), true, true),
    ])
    func protectsLiveWorkIncludingReplacedShellsAndStoppedJobs(
        _ activity: TerminalCloseActivity, withoutInputRequest: Bool, withInputRequest: Bool
    ) {
        #expect(activity.requiresConfirmation(needsInput: false) == withoutInputRequest)
        #expect(activity.requiresConfirmation(needsInput: true) == withInputRequest)
    }

    @Test(
        arguments: [
            (nil, false, [], [], .proceed),
            (nil, false, [1], [], .confirm(1)),
            (nil, false, [1, 2], [1], .confirm(2)),
            (nil, false, [1], [1, 2], .proceed),
            (nil, false, [1], [2], .confirm(1)),
            (.quit(1), false, [], [], .wait),
            (.close, false, [1], [], .cancel),
            (.closePane, false, [1], [], .cancel),
            (.closeTab, true, [1], [], .wait),
        ] as [(TerminalClosePrompt?, Bool, [Int], [Int], TerminalQuitDecision)])
    func decidesWhetherQuitCanStart(
        prompt: TerminalClosePrompt?, isWaiting: Bool, protected: [Int], approved: [Int],
        expected: TerminalQuitDecision
    ) {
        #expect(
            TerminalClosePolicy.quit(
                pending: prompt, isWaiting: isWaiting, protectedSessions: Set(protected),
                approvedSessions: Set(approved)) == expected)
    }
}
