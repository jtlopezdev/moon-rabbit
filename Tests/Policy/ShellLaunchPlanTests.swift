import Testing

@testable import MoonRabbit

struct ShellLaunchPlanTests {
    @Test
    func usesTheAccountsShellAsALoginShell() {
        let plan = ShellLaunchPlan.login(shell: "/opt/homebrew/bin/fish", homeDirectory: "/home")
        #expect(plan.executable == "/opt/homebrew/bin/fish")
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
        #expect(plan.arguments.isEmpty)
        #expect(plan.argumentZero == "-zsh")
        #expect(plan.directory == "/home")
    }

    @Test
    func changesOnlyTheStartingDirectoryWhenAvailable() {
        let plan = ShellLaunchPlan(
            executable: "/bin/sh", arguments: ["-i"], argumentZero: "-sh", directory: "/home")
        let moved = plan.startingIn("/tmp/project")
        #expect(moved.executable == plan.executable)
        #expect(moved.arguments == plan.arguments)
        #expect(moved.argumentZero == plan.argumentZero)
        #expect(moved.directory == "/tmp/project")
        #expect(plan.startingIn(nil) == plan)
    }

}
