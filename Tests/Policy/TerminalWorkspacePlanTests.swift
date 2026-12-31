import Foundation
import Testing

@testable import MoonRabbit

private typealias Workspace = TerminalWorkspaceSnapshot

extension Workspace {
    fileprivate init(json: String) throws {
        self = try JSONDecoder().decode(Self.self, from: Data(json.utf8))
    }

    fileprivate func roundTrip() throws -> Self {
        try JSONDecoder().decode(Self.self, from: JSONEncoder().encode(self))
    }
}

struct TerminalWorkspacePlanTests {
    private let login = ShellLaunchPlan.login(shell: nil, homeDirectory: "/home")

    @Test(arguments: [
        "broken", #"{"version":3,"groups":[{"directories":["/new"]}]}"#,
        #"{"version":2,"groups":[]}"#, #"{"version":2,"groups":[false,{"directories":[]}]}"#,
    ])
    func workspaceWithoutRestorableGroupsCannotBeReplaced(json: String) {
        #expect(Workspace(restoring: Data(json.utf8)) == nil)
    }

    @Test(arguments: [nil, -1, 1, Int.max] as [Int?])
    func restoresTheSurvivingTabWithoutAValidDirectoryOrSelection(_ selection: Int?) throws {
        let selected = selection.map { ",\"selectedTab\":\($0)" } ?? ""
        let json = #"{"version":2,"groups":[false,{"directories":[null]\#(selected)}]}"#
        let snapshot = try #require(Workspace(restoring: Data(json.utf8)))
        #expect(snapshot.groups.map(\.directories) == [[nil]])
        let window = try #require(restore(snapshot)?.groups.first)
        #expect(window.tabs.map(\.launchPlan) == [login] && window.selectedTab == 0)
        #expect(window.tabs.map(\.customTitle) == [nil])
    }

    @Test
    func rejectsEmptyAndUnsupportedWorkspaces() throws {
        let empty = Workspace(groups: [.init(directories: [], selectedTab: 0)])
        #expect(restore(empty) == nil)

        let later = #"{"version":3,"groups":[],"frontGroup":0}"#
        #expect(throws: DecodingError.self) { try Workspace(json: later) }
    }

    @Test(arguments: [0, 1])
    func migratesVersionOneToOneGroupAndWritesVersionTwo(titledTab: Int) throws {
        let migrated = try Workspace(
            json:
                #"{"version":1,"directories":["/one",null],"selectedTab":1,"customTabTitles":{"\#(titledTab)":"Review"}}"#
        )
        let decoded = try migrated.roundTrip()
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
        let snapshot = try Workspace(
            json: """
                {"version":2,\(front)"groups":[
                    {"directories":["/one","/two"],"selectedTab":"damaged"}, false,
                    {"directories":[],"selectedTab":0},
                    {"directories":["/two"],"selectedTab":0,"frame":"damaged"}
                ]}
                """)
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
        let snapshot = try Workspace(
            json: """
                {"version":2,"groups":[{
                    "directories":["/one",42,"/two"],"selectedTab":1,
                    "customTabTitles":{"1":"Keep this tab"},"splits":{
                        "0":{"direction":"unknown","selectsSecondary":false},
                        "1":{"direction":"right","directory":42,"selectsSecondary":true,"dividerFraction":0.7}
                    }
                }],"frontGroup":0}
                """)
        let group = try #require(restore(snapshot)?.groups.first)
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
        let first = Workspace.Group(
            directories: ["/one", "/absent"], selectedTab: 1,
            frame: CGRect(x: 800, y: -50, width: 450, height: 300))
        let second = Workspace.Group(
            directories: ["/two"], selectedTab: 0,
            frame: CGRect(x: 60, y: 70, width: 480, height: 310))
        let plan = try #require(restore(Workspace(groups: [first, second], frontGroup: 1)))
        #expect(plan.frontGroup == 1)
        #expect(plan.groups.map(\.selectedTab) == [1, 0])
        #expect(plan.groups.map(\.frame) == [first.frame, second.frame])
        #expect(
            plan.groups.flatMap(\.tabs).map(\.launchPlan.directory) == ["/one", "/home", "/two"])
    }

    private func restore(_ snapshot: Workspace) -> TerminalWorkspacePlan? {
        TerminalWorkspacePlan(
            snapshot: snapshot, defaultPlan: login, availableDirectories: ["/one", "/two"])
    }
}

struct TerminalSplitWorkspacePlanTests {
    private let login = ShellLaunchPlan(
        executable: "/bin/bash", arguments: ["-i"], argumentZero: "-bash",
        directory: "/home", environment: ["LC_ALL": "C"])

    @Test
    func resolvesEachRestoredPaneIndependentlyAndIgnoresSplitEntriesWithoutATab() throws {
        let snapshot = Workspace(groups: [
            .init(
                directories: ["/one", "/deleted-primary", nil], selectedTab: 2,
                customTabTitles: [1: "Review", 7: "Out of range"],
                splits: [
                    0: .init(
                        direction: .right, directory: "/deleted-secondary", selectsSecondary: false),
                    1: .init(
                        direction: .below, directory: "/two", selectsSecondary: true,
                        dividerFraction: 0.65),
                    7: .init(direction: .right, directory: "/out-of-range", selectsSecondary: true),
                ])
        ])
        let decoded = try snapshot.roundTrip()
        let plan = try #require(restoreGroup(decoded, directories: ["/one", "/two"]))
        #expect(plan.selectedTab == 2)
        #expect(plan.tabs.map(\.launchPlan) == [login.inheriting("/one"), login, login])
        #expect(plan.tabs.map(\.customTitle) == [nil, "Review", nil])
        let right = try #require(plan.tabs[0].split)
        #expect(right.direction == .right && right.launchPlan == login && !right.selectsSecondary)
        let below = try #require(plan.tabs[1].split)
        #expect(below.direction == .below && below.launchPlan == login.inheriting("/two"))
        #expect(right.dividerFraction == nil && below.dividerFraction == 0.65)
        #expect(below.selectsSecondary && plan.tabs[2].split == nil)
    }

    @Test(arguments: [
        ("", nil as Double?),
        (#", "dividerFraction": null"#, nil),
        (#", "dividerFraction": "unknown""#, nil),
        (#", "dividerFraction": 1.2"#, nil),
        (#", "dividerFraction": 0.25"#, 0.25),
    ])
    func legacyOrMalformedSplitFractionsPreserveTheRestOfThePane(
        jsonField: String, fraction: Double?
    ) throws {
        let snapshot = try Workspace(
            json: """
                {"version":1,"directories":["/one"],"selectedTab":0,
                "splits":{"0":{"direction":"below","directory":"/side","selectsSecondary":true\(jsonField)}}}
                """)
        let plan = try #require(restoreGroup(snapshot, directories: ["/one", "/side"]))
        let split = try #require(plan.tabs.first?.split)
        #expect(split.direction == .below && split.selectsSecondary)
        #expect(split.launchPlan.directory == "/side" && split.dividerFraction == fraction)
    }

    @Test
    func malformedSplitEntriesLeaveValidTabsAndPanesInTheVersionOneWorkspace() throws {
        try checkLegacyTabs(
            titles: #"{"1":"Review"}"#, expectedTitle: "Review",
            extraSplits: """
                "0":{"direction":"diagonal","selectsSecondary":true},
                "01":{"direction":"right","directory":"/wrong","selectsSecondary":false},
                "9":42,
                """)
    }

    @Test(arguments: [
        (#"{"0":42,"1":"Review"}"#, "Review" as String?),
        ("false", nil),
    ])
    func malformedTabTitlesLeaveTheRestOfTheWorkspaceIntact(
        titles: String, secondTitle: String?
    ) throws {
        try checkLegacyTabs(titles: titles, expectedTitle: secondTitle)
    }

    private func checkLegacyTabs(titles: String, expectedTitle: String?, extraSplits: String = "")
        throws
    {
        let snapshot = try Workspace(
            json: """
                {"version":1,"directories":["/one","/two"],"selectedTab":1,
                "customTabTitles":\(titles),"splits":{
                    \(extraSplits)
                    "1":{"direction":"below","directory":"/side","selectsSecondary":true}
                }}
                """)
        let plan = try #require(restoreGroup(snapshot, directories: snapshot.directoryCandidates))
        #expect(plan.tabs.map(\.launchPlan.directory) == ["/one", "/two"])
        #expect(plan.tabs.map(\.customTitle) == [nil, expectedTitle] && plan.selectedTab == 1)
        #expect(plan.tabs[0].split == nil)
        #expect(plan.tabs[1].split?.direction == .below)
        #expect(plan.tabs[1].split?.launchPlan.directory == "/side")
        #expect(snapshot.directoryCandidates == ["/one", "/two", "/side"])
    }

    private func restoreGroup(
        _ snapshot: Workspace, directories: Set<String>
    ) -> TerminalWorkspacePlan.Group? {
        TerminalWorkspacePlan(
            snapshot: snapshot, defaultPlan: login, availableDirectories: directories)?.groups.first
    }
}
