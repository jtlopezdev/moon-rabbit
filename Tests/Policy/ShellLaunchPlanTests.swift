import Testing

@testable import MoonRabbit

struct ShellLaunchPlanTests {
    @Test
    func usesTheAccountsShellAsALoginShell() {
        let plan = ShellLaunchPlan.login(shell: "/opt/homebrew/bin/fish", homeDirectory: "/home")
        #expect(plan.executable == "/opt/homebrew/bin/fish")
        #expect(plan.environment == ["SHELL": "/opt/homebrew/bin/fish"])
        #expect(plan.arguments.isEmpty)
        #expect(plan.argumentZero == "-fish")
        #expect(plan.directory == "/home")
    }

    @Test(arguments: [("/bin/zsh", "zsh"), ("utility", "utility"), ("/", "Shell"), ("", "Shell")])
    func usesTheExecutableBasenameAsTheShellTitle(executable: String, expected: String) {
        let plan = ShellLaunchPlan(
            executable: executable, arguments: [], argumentZero: "fixture", directory: "/home")
        #expect(plan.shellName == expected)
    }

    @Test(arguments: [nil, "", "fish", "/"] as [String?])
    func fallsBackWhenTheAccountHasNoAbsoluteShell(shell: String?) {
        let plan = ShellLaunchPlan.login(shell: shell, homeDirectory: "/home")
        #expect(plan.executable == "/bin/zsh")
        #expect(plan.environment == ["SHELL": "/bin/zsh"])
        #expect(plan.arguments.isEmpty)
        #expect(plan.argumentZero == "-zsh")
        #expect(plan.directory == "/home")
    }

    @Test
    func changesOnlyTheStartingDirectoryWhenAvailable() {
        let plan = ShellLaunchPlan(
            executable: "/bin/sh", arguments: ["-i"], argumentZero: "-sh", directory: "/home")
        #expect(plan.environment.isEmpty)
        let moved = plan.startingIn("/tmp/project")
        #expect(moved.executable == plan.executable)
        #expect(moved.arguments == plan.arguments)
        #expect(moved.argumentZero == plan.argumentZero)
        #expect(moved.directory == "/tmp/project")
        #expect(moved.fallbackDirectory == nil)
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
