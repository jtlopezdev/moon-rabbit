import Testing

@testable import MoonRabbit

struct TerminalTabTitleTests {
    @Test
    func trimsAnExplicitProgramTitle() {
        #expect(TerminalTabTitle.explicit("  Server logs  ") == "Server logs")
        #expect(TerminalTabTitle.explicit(" \n") == nil)
    }

    @Test(arguments: [
        (TerminalTabTitle.ShellEnd.exited(nil), "Shell exited"),
        (.exited(0), "Shell exited"),
        (.exited(1), "Shell exited (status 1)"),
        (.drainTimedOut(7), "Shell exited (status 7) — Final output may be incomplete"),
        (.launchFailed, "Shell launch failed"),
    ])
    func shellOutcomeSurvivesCustomTitlesAndAttention(end: TerminalTabTitle.ShellEnd, label: String)
    {
        let title = TerminalTabTitle.shellEnded(end)
        #expect(title.label == "Moon Rabbit — " + label)
        #expect(title.toolTip == "Moon Rabbit — " + label)
        #expect(title.titlebarSubtitle(hasCustomTitle: true, attention: "") == label)
        #expect(
            title.titlebarSubtitle(hasCustomTitle: false, attention: "Result Ready")
                == "Result Ready")
        #expect(
            title.titlebarSubtitle(hasCustomTitle: true, attention: "Result Ready")
                == "Result Ready – " + label)
    }

    @Test(
        arguments: [
            ("/Users/jamie", "/Users/jamie/", "~"),
            ("/Users/jamie/My Project/Sources", "/Users/jamie", "~/My Project/Sources"),
            ("/Users/jamie-sandbox", "/Users/jamie", "/Users/jamie-sandbox"),
            ("/Users/jamie", "Users/jamie", "/Users/jamie"),
            ("/private/tmp", "/", "/private/tmp"),
            ("project", "/Users/jamie", nil),
            (nil, "/Users/jamie", nil),
        ] as [(String?, String, String?)])
    func abbreviatesOnlyFoldersInsideHome(
        _ example: (directory: String?, home: String, expected: String?)
    ) {
        #expect(
            TerminalTabTitle.folderLabel(directory: example.directory, homeDirectory: example.home)
                == example.expected)
    }

    @Test(arguments: [
        ("/Users/jamie/My Project/", "/Users/jamie", "My Project"),
        ("/Users/jamie", "/Users/jamie/", "~"),
        ("/", "/", "/"),
        ("/Volumes/Other/jamie", "/Users/jamie", "jamie"),
        ("/Users/jamie", "Users/jamie", "jamie"),
        (nil, "/Users/jamie", "fish"),
        ("", "/Users/jamie", "fish"),
        ("relative/path", "/Users/jamie", "fish"),
    ])
    func labelsAbsoluteDirectoriesOrFallsBackToTheShell(
        _ example: (directory: String?, homeDirectory: String, expected: String)
    ) {
        #expect(
            TerminalTabTitle.label(
                directory: example.directory, homeDirectory: example.homeDirectory,
                shellName: "fish") == example.expected)
    }
}
