import Testing

@testable import MoonRabbit

struct TerminalWorkspacePlanTests {
    @Test
    func findsAvailableDirectoriesAndPreservesTheLoginPlan() throws {
        let login = ShellLaunchPlan(
            executable: "/bin/zsh", arguments: [], argumentZero: "-zsh",
            directory: "/home", environment: ["TERM": "xterm-256color"])
        let snapshot = TerminalWorkspaceSnapshot(
            directories: ["/project", "/deleted", nil], selectedTab: 2,
            customTabTitles: [1: "Review", 3: "Missing tab"])
        let plan = try #require(
            TerminalWorkspacePlan(
                snapshot: snapshot, defaultPlan: login, availableDirectories: ["/project"]))
        #expect(plan.tabs.map(\.launchPlan) == [login.startingIn("/project"), login, login])
        #expect(plan.tabs.map(\.customTitle) == [nil, "Review", nil])
        #expect(plan.selectedTab == 2)
    }

    @Test(arguments: [-1, 1, Int.max])
    func invalidSelectionFallsBackToFirstTab(_ selection: Int) throws {
        let login = ShellLaunchPlan.login(shell: nil, homeDirectory: "/home")
        let snapshot = TerminalWorkspaceSnapshot(directories: [nil], selectedTab: selection)
        let plan = try #require(
            TerminalWorkspacePlan(snapshot: snapshot, defaultPlan: login, availableDirectories: []))
        #expect(plan.tabs.map(\.launchPlan) == [login] && plan.selectedTab == 0)
        #expect(plan.tabs.map(\.customTitle) == [nil])
    }

    @Test(arguments: [
        TerminalWorkspaceSnapshot(directories: [], selectedTab: 0),
        TerminalWorkspaceSnapshot(directories: [nil], selectedTab: 0, version: 2),
    ])
    func rejectsEmptyAndUnsupportedWorkspaces(_ snapshot: TerminalWorkspaceSnapshot) {
        let login = ShellLaunchPlan.login(shell: nil, homeDirectory: "/home")
        #expect(
            TerminalWorkspacePlan(snapshot: snapshot, defaultPlan: login, availableDirectories: [])
                == nil)
    }
}
