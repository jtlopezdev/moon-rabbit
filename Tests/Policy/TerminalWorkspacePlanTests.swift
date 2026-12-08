import Testing

@testable import MoonRabbit

struct TerminalWorkspacePlanTests {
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
