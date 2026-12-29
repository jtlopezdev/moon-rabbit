import Testing

@testable import MoonRabbit

struct ShellLaunchPlanTests {
    @Test(arguments: [
        ("/opt/homebrew/bin/fish" as String?, "/opt/homebrew/bin/fish", "-fish"),
        (nil, "/bin/zsh", "-zsh"), ("", "/bin/zsh", "-zsh"),
        ("fish", "/bin/zsh", "-zsh"), ("/", "/bin/zsh", "-zsh"),
    ])
    func usesTheAccountsAbsoluteShellOrZshForLogin(
        shell: String?, executable: String, argumentZero: String
    ) {
        let plan = ShellLaunchPlan.login(shell: shell, homeDirectory: "/home")
        #expect(plan.executable == executable)
        #expect(plan.environment == ["SHELL": executable])
        #expect(plan.arguments.isEmpty)
        #expect(plan.argumentZero == argumentZero)
        #expect(plan.directory == "/home")
    }

    @Test(arguments: [("/bin/zsh", "zsh"), ("utility", "utility"), ("/", "Shell"), ("", "Shell")])
    func usesTheExecutableBasenameAsTheShellTitle(executable: String, expected: String) {
        let plan = ShellLaunchPlan(
            executable: executable, arguments: [], argumentZero: "fixture", directory: "/home")
        #expect(plan.shellName == expected)
    }

    @Test
    func changesOnlyTheStartingDirectoryWhenAvailable() {
        let plan = ShellLaunchPlan(
            executable: "/bin/sh", arguments: ["-i"], argumentZero: "-sh", directory: "/home")
        #expect(plan.environment.isEmpty)
        let moved = plan.startingIn("/tmp/project")
        #expect(
            moved
                == ShellLaunchPlan(
                    executable: "/bin/sh", arguments: ["-i"], argumentZero: "-sh",
                    directory: "/tmp/project"))
        #expect(plan.startingIn(nil) == plan)
    }

    @Test
    func onlyInheritedFoldersCanFallBackToThePlannedHome() {
        let home = ShellLaunchPlan.login(shell: "/bin/zsh", homeDirectory: "/home")
        let project = home.inheriting("/project")
        #expect(project.directory == "/project")
        #expect(project.environment == home.environment)
        #expect(project.fallbackDirectory == "/home")
        #expect(home.inheriting(nil) == home)
        #expect(home.inheriting("/home") == home)
        #expect(project.startingIn("/explicit").fallbackDirectory == nil)
        let history = ShellHistoryIntegration(zshStartupDirectory: "/bundle")
        #expect(project.enablingHistory(history, zshDirectory: nil).fallbackDirectory == "/home")
    }
}
