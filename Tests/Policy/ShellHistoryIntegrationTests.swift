import Testing

@testable import MoonRabbit

struct ShellHistoryIntegrationTests {
    private let integration = ShellHistoryIntegration(zshStartupDirectory: "/bundle/zsh")

    @Test(arguments: [nil, "", "/home/custom profiles"] as [String?])
    func preservesTheOriginalZshDirectory(directory: String?) {
        let environment = integration.environment(for: "-zsh", zshDirectory: directory)
        #expect(environment["ZDOTDIR"] == "/bundle/zsh")
        #expect(environment["MOON_RABBIT_ZDOTDIR"] == directory)
    }

    @Test(arguments: ["-bash", "-fish", "-sh", "-nu", "zsh", ""])
    func otherShellsKeepTheirNativeStartup(argumentZero: String) {
        #expect(integration.environment(for: argumentZero, zshDirectory: "/home").isEmpty)
    }

    @Test
    func missingResourcesLeaveTheLaunchAlone() {
        let missing = ShellHistoryIntegration(zshStartupDirectory: nil)
        #expect(missing.environment(for: "-zsh", zshDirectory: "/home").isEmpty)
    }

    @Test
    func configuredCommandsKeepTheirArgumentsAndEnvironment() {
        let command = ShellLaunchPlan(
            executable: "/bin/zsh", arguments: ["-f", "-i"], argumentZero: "-zsh",
            directory: "/tmp", environment: ["ZDOTDIR": "/user"])
        #expect(command.enablingHistory(integration, zshDirectory: "/home") == command)
    }

    @Test
    func newTabsKeepTheLoginShellIntegrationWhenTheyInheritADirectory() {
        let plan = ShellLaunchPlan.login(shell: nil, homeDirectory: "/home")
            .enablingHistory(integration, zshDirectory: nil)
        let tab = plan.startingIn("/project")
        #expect(tab.directory == "/project")
        #expect(tab.environment == ["SHELL": "/bin/zsh", "ZDOTDIR": "/bundle/zsh"])
        #expect(tab.executable == "/bin/zsh" && tab.argumentZero == "-zsh")
    }

    @Test
    func theStartupShimReplacesTheLoginPlansZshDirectory() {
        let login = ShellLaunchPlan(
            executable: "/bin/zsh", arguments: [], argumentZero: "-zsh",
            directory: "/home", environment: ["ZDOTDIR": "/user", "LANG": "C"])
        let integrated = login.enablingHistory(integration, zshDirectory: "/user")
        #expect(
            integrated.environment == [
                "ZDOTDIR": "/bundle/zsh", "MOON_RABBIT_ZDOTDIR": "/user", "LANG": "C",
            ])
    }
}
