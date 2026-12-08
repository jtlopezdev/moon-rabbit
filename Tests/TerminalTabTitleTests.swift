import Testing

@testable import MoonRabbit

struct TerminalTabTitleTests {
    @Test
    func trimsAnExplicitProgramTitle() {
        #expect(TerminalTabTitle.explicit("  Server logs  ") == "Server logs")
        #expect(TerminalTabTitle.explicit(" \n") == nil)
    }

    @Test
    func displaysNonzeroExitStatuses() {
        #expect(TerminalTabTitle.shellEnded(.exited(nil)).label == "Moon Rabbit — Shell exited")
        #expect(TerminalTabTitle.shellEnded(.exited(0)).label == "Moon Rabbit — Shell exited")
        #expect(
            TerminalTabTitle.shellEnded(.exited(1)).label == "Moon Rabbit — Shell exited (status 1)"
        )
    }

    @Test
    func keepsAttentionAndShellStatusInTheNamedTitlebar() {
        let title = TerminalTabTitle.shellEnded(.exited(7))
        #expect(
            title.titlebarSubtitle(hasCustomTitle: false, attention: "Result Ready")
                == "Result Ready")
        #expect(
            title.titlebarSubtitle(hasCustomTitle: true, attention: "") == "Shell exited (status 7)"
        )
        #expect(
            title.titlebarSubtitle(hasCustomTitle: true, attention: "Result Ready")
                == "Result Ready – Shell exited (status 7)")
    }

    @Test(arguments: [
        ("/Users/jamie/My Project/", "/Users/jamie", "My Project"),
        ("/Users/jamie", "/Users/jamie/", "~"),
        ("/", "/", "/"),
        ("/Volumes/Other/jamie", "/Users/jamie", "jamie"),
        ("/Users/jamie", "Users/jamie", "jamie"),
    ])
    func labelsAbsoluteDirectories(
        _ example: (directory: String, homeDirectory: String, expected: String)
    ) {
        #expect(
            TerminalTabTitle.label(
                directory: example.directory, homeDirectory: example.homeDirectory,
                shellName: "zsh") == example.expected)
    }

    @Test(arguments: [nil, "", "relative/path"] as [String?])
    func usesTheShellNameWithoutAnAbsoluteDirectory(directory: String?) {
        #expect(
            TerminalTabTitle.label(
                directory: directory, homeDirectory: "/Users/jamie",
                shellName: "fish") == "fish")
    }
}
