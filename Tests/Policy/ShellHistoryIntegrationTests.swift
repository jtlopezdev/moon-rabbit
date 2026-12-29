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

    @Test
    func onlyLoginZshWithTheStartupShimChangesTheEnvironment() {
        for argument in ["-bash", "-fish", "-sh", "-nu", "zsh", ""] {
            #expect(
                integration.environment(for: argument, zshDirectory: "/home").isEmpty, "\(argument)"
            )
        }
        let missing = ShellHistoryIntegration(zshStartupDirectory: nil)
        #expect(missing.environment(for: "-zsh", zshDirectory: "/home").isEmpty)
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
    func theStartupShimReplacesZshDirectoryOnlyForAnUnconfiguredLogin() {
        func launch(arguments: [String]) -> ShellLaunchPlan {
            ShellLaunchPlan(
                executable: "/bin/zsh", arguments: arguments, argumentZero: "-zsh",
                directory: "/home", environment: ["ZDOTDIR": "/user", "LANG": "C"])
        }
        let command = launch(arguments: ["-f", "-i"])
        #expect(command.enablingHistory(integration, zshDirectory: "/home") == command)
        let integrated = launch(arguments: []).enablingHistory(integration, zshDirectory: "/user")
        #expect(
            integrated.environment == [
                "ZDOTDIR": "/bundle/zsh", "MOON_RABBIT_ZDOTDIR": "/user", "LANG": "C",
            ])
    }
}
