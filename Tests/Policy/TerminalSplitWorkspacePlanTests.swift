import Foundation
import Testing

@testable import MoonRabbit

struct TerminalSplitWorkspacePlanTests {
    @Test
    func restoresLiteralVersionOneWorkspacesAsSinglePaneTabs() throws {
        let legacy = Data(
            #"{"version":1,"directories":["/one",null],"selectedTab":1,"customTabTitles":{"0":"Review"}}"#
                .utf8)
        let snapshot = try JSONDecoder().decode(TerminalWorkspaceSnapshot.self, from: legacy)
        let plan = try #require(
            TerminalWorkspacePlan(
                snapshot: snapshot, defaultPlan: login, availableDirectories: ["/one"]))
        #expect(plan.selectedTab == 1)
        #expect(plan.tabs.map(\.launchPlan) == [login.startingIn("/one"), login])
        #expect(plan.tabs.map(\.customTitle) == ["Review", nil])
        #expect(plan.tabs.allSatisfy { $0.split == nil })
    }

    @Test
    func resolvesEachRestoredPaneIndependentlyAndIgnoresSplitEntriesWithoutATab() throws {
        let snapshot = TerminalWorkspaceSnapshot(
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
        let encoded = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(TerminalWorkspaceSnapshot.self, from: encoded)
        let plan = try #require(
            TerminalWorkspacePlan(
                snapshot: decoded, defaultPlan: login, availableDirectories: ["/one", "/two"]))
        #expect(plan.selectedTab == 2)
        #expect(plan.tabs.map(\.launchPlan) == [login.startingIn("/one"), login, login])
        #expect(plan.tabs.map(\.customTitle) == [nil, "Review", nil])
        let right = try #require(plan.tabs[0].split)
        #expect(right.direction == .right && right.launchPlan == login && !right.selectsSecondary)
        let below = try #require(plan.tabs[1].split)
        #expect(below.direction == .below && below.launchPlan == login.startingIn("/two"))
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
        let payload = Data(
            """
            {"version":1,"directories":["/one"],"selectedTab":0,
            "splits":{"0":{"direction":"below","directory":"/side","selectsSecondary":true\(jsonField)}}}
            """.utf8)
        let snapshot = try JSONDecoder().decode(TerminalWorkspaceSnapshot.self, from: payload)
        let plan = try #require(
            TerminalWorkspacePlan(
                snapshot: snapshot, defaultPlan: login, availableDirectories: ["/one", "/side"]))
        let split = try #require(plan.tabs.first?.split)
        #expect(split.direction == .below && split.selectsSecondary)
        #expect(split.launchPlan.directory == "/side" && split.dividerFraction == fraction)
    }

    @Test
    func malformedSplitEntriesLeaveValidTabsAndPanesInTheVersionOneWorkspace() throws {
        let snapshot = try JSONDecoder().decode(
            TerminalWorkspaceSnapshot.self, from: malformedSplitWorkspace)
        let plan = try #require(
            TerminalWorkspacePlan(
                snapshot: snapshot, defaultPlan: login,
                availableDirectories: snapshot.directoryCandidates))
        #expect(plan.tabs.map(\.launchPlan.directory) == ["/one", "/two"])
        #expect(plan.tabs.map(\.customTitle) == [nil, "Review"] && plan.selectedTab == 1)
        #expect(plan.tabs[0].split == nil)
        #expect(plan.tabs[1].split?.direction == .below)
        #expect(plan.tabs[1].split?.launchPlan.directory == "/side")
        #expect(snapshot.directoryCandidates == ["/one", "/two", "/side"])
    }

    @Test(arguments: [
        (#"{"0":42,"1":"Review"}"#, "Review" as String?),
        ("false", nil),
    ])
    func malformedTabTitlesLeaveTheRestOfTheWorkspaceIntact(
        titles: String, secondTitle: String?
    ) throws {
        let data = Data(
            """
            {"version":1,"directories":["/one","/two"],"selectedTab":1,
            "customTabTitles":\(titles),
            "splits":{"1":{"direction":"below","directory":"/side","selectsSecondary":true}}}
            """.utf8)
        let snapshot = try JSONDecoder().decode(TerminalWorkspaceSnapshot.self, from: data)
        let plan = try #require(
            TerminalWorkspacePlan(
                snapshot: snapshot, defaultPlan: login,
                availableDirectories: snapshot.directoryCandidates))

        #expect(plan.tabs.map(\.launchPlan.directory) == ["/one", "/two"])
        #expect(plan.tabs.map(\.customTitle) == [nil, secondTitle] && plan.selectedTab == 1)
        #expect(plan.tabs[1].split?.launchPlan.directory == "/side")
    }

    private var malformedSplitWorkspace: Data {
        Data(
            #"""
            {
              "version": 1,
              "directories": ["/one", "/two"],
              "selectedTab": 1,
              "customTabTitles": {"1": "Review"},
              "splits": {
                "0": {"direction": "diagonal", "selectsSecondary": true},
                "1": {"direction": "below", "directory": "/side", "selectsSecondary": true},
                "01": {"direction": "right", "directory": "/wrong", "selectsSecondary": false},
                "9": 42
              }
            }
            """#.utf8)
    }

    private var login: ShellLaunchPlan {
        ShellLaunchPlan(
            executable: "/bin/bash", arguments: ["-i"], argumentZero: "-bash",
            directory: "/home", environment: ["LC_ALL": "C"])
    }
}
