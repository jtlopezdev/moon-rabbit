import Foundation
import Testing

@testable import MoonRabbit

struct TerminalWorkspacePlanTests {
    @Test(arguments: [
        "broken", #"{"version":3,"groups":[{"directories":["/new"]}]}"#,
        #"{"version":2,"groups":[]}"#, #"{"version":2,"groups":[false,{"directories":[]}]}"#,
    ])
    func workspaceWithoutRestorableGroupsCannotBeReplaced(json: String) {
        #expect(TerminalWorkspaceSnapshot(restoring: Data(json.utf8)) == nil)
    }

    @Test(arguments: [nil, -1, 1, Int.max] as [Int?])
    func restoresTheSurvivingTabWithoutAValidDirectoryOrSelection(_ selection: Int?) throws {
        let selected = selection.map { ",\"selectedTab\":\($0)" } ?? ""
        let json = """
            {"version":2,"groups":[false,{"directories":[null]\(selected)}]}
            """
        let snapshot = try #require(TerminalWorkspaceSnapshot(restoring: Data(json.utf8)))
        #expect(snapshot.groups.map(\.directories) == [[nil]])
        let plan = try #require(restore(snapshot))
        let window = try #require(plan.groups.first)
        #expect(window.tabs.map(\.launchPlan) == [login] && window.selectedTab == 0)
        #expect(window.tabs.map(\.customTitle) == [nil])
    }

    @Test
    func rejectsEmptyAndUnsupportedWorkspaces() throws {
        let empty = TerminalWorkspaceSnapshot(groups: [.init(directories: [], selectedTab: 0)])
        #expect(restore(empty) == nil)

        let later = Data(#"{"version":3,"groups":[],"frontGroup":0}"#.utf8)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(TerminalWorkspaceSnapshot.self, from: later)
        }
    }

    @Test(arguments: [0, 1])
    func migratesVersionOneToOneGroupAndWritesVersionTwo(titledTab: Int) throws {
        let data = Data(
            #"{"version":1,"directories":["/one",null],"selectedTab":1,"customTabTitles":{"\#(titledTab)":"Review"}}"#
                .utf8)
        let migrated = try JSONDecoder().decode(TerminalWorkspaceSnapshot.self, from: data)
        let encoded = try JSONEncoder().encode(migrated)
        let decoded = try JSONDecoder().decode(TerminalWorkspaceSnapshot.self, from: encoded)
        #expect(decoded.version == 2 && decoded.groups.count == 1 && decoded.frontGroup == 0)
        let group = try #require(decoded.groups.first)
        #expect(group.directories == ["/one", nil] && group.selectedTab == 1)
        #expect(group.customTabTitles?[titledTab] == "Review" && group.frame == nil)
        let titles: [String?] = titledTab == 0 ? ["Review", nil] : [nil, "Review"]
        for snapshot in [migrated, decoded] {
            let restored = try #require(restore(snapshot)?.groups.first)
            #expect(restored.selectedTab == 1)
            #expect(restored.tabs.map(\.launchPlan) == [login.inheriting("/one"), login])
            #expect(restored.tabs.map(\.customTitle) == titles)
            #expect(restored.tabs.allSatisfy { $0.split == nil })
        }
    }

    @Test(arguments: [(3 as Int?, 1), (1, 0), (-1, 0), (99, 0), (nil, 0)])
    func malformedGroupsKeepSurvivingGroupsInOrder(preferred: Int?, expected: Int) throws {
        let front = preferred.map { "\"frontGroup\":\($0)," } ?? ""
        let data = Data(
            """
            {"version":2,\(front)"groups":[
                {"directories":["/one","/two"],"selectedTab":"damaged"}, false,
                {"directories":[],"selectedTab":0},
                {"directories":["/two"],"selectedTab":0,"frame":"damaged"}
            ]}
            """.utf8)
        let snapshot = try JSONDecoder().decode(TerminalWorkspaceSnapshot.self, from: data)
        let plan = try #require(restore(snapshot))
        #expect(plan.frontGroup == expected)
        #expect(plan.groups.map(\.selectedTab) == [0, 0])
        #expect(
            plan.groups.map { $0.tabs.map(\.launchPlan.directory) } == [
                ["/one", "/two"], ["/two"],
            ])
        #expect(plan.groups.allSatisfy { $0.frame == nil })
    }

    @Test
    func corruptDirectoryKeepsTheTabSlotAndItsSelection() throws {
        let data = Data(
            """
            {"version":2,"groups":[{
                "directories":["/one",42,"/two"],"selectedTab":1,
                "customTabTitles":{"1":"Keep this tab"},"splits":{
                    "0":{"direction":"unknown","selectsSecondary":false},
                    "1":{"direction":"right","directory":42,"selectsSecondary":true,"dividerFraction":0.7}
                }
            }],"frontGroup":0}
            """.utf8)
        let snapshot = try JSONDecoder().decode(TerminalWorkspaceSnapshot.self, from: data)
        let plan = try #require(restore(snapshot))
        let group = try #require(plan.groups.first)
        #expect(group.selectedTab == 1)
        #expect(group.tabs.map(\.launchPlan.directory) == ["/one", "/home", "/two"])
        #expect(group.tabs[1].customTitle == "Keep this tab")
        #expect(group.tabs[0].split == nil)
        let split = try #require(group.tabs[1].split)
        #expect(split.direction == .right && split.launchPlan.directory == "/home")
        #expect(split.selectsSecondary && split.dividerFraction == 0.7)
    }

    @Test
    func preservesSavedFramesIndependentlyOfAvailableFolders() throws {
        let first = TerminalWorkspaceSnapshot.Group(
            directories: ["/one", "/absent"], selectedTab: 1,
            frame: CGRect(x: 800, y: -50, width: 450, height: 300))
        let second = TerminalWorkspaceSnapshot.Group(
            directories: ["/two"], selectedTab: 0,
            frame: CGRect(x: 60, y: 70, width: 480, height: 310))
        let plan = try #require(
            restore(
                TerminalWorkspaceSnapshot(groups: [first, second], frontGroup: 1)))
        #expect(plan.frontGroup == 1)
        #expect(plan.groups.map(\.selectedTab) == [1, 0])
        #expect(plan.groups.map(\.frame) == [first.frame, second.frame])
        #expect(
            plan.groups.flatMap(\.tabs).map(\.launchPlan.directory) == ["/one", "/home", "/two"])
    }

    private func restore(_ snapshot: TerminalWorkspaceSnapshot) -> TerminalWorkspacePlan? {
        TerminalWorkspacePlan(
            snapshot: snapshot, defaultPlan: login, availableDirectories: ["/one", "/two"])
    }

    private var login: ShellLaunchPlan {
        ShellLaunchPlan.login(shell: nil, homeDirectory: "/home")
    }
}
