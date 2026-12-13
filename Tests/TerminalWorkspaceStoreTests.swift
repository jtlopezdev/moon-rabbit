import Foundation
import Testing

@testable import MoonRabbit

@MainActor
struct TerminalWorkspaceStoreTests {
    private let key = "terminalWorkspace"
    private let unreadable = Data([0xFF])
    private let layout = TerminalWorkspaceSnapshot(groups: [
        .init(directories: ["/project"], selectedTab: 0)
    ])

    @Test(arguments: [false, true])
    func encodingFailureKeepsTheLastGoodLayout(recovering: Bool) {
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = TerminalWorkspaceStore(defaults: defaults)
        if recovering { defaults.set(unreadable, forKey: key) }
        store.save(layout)
        let frame = CGRect(x: CGFloat.infinity, y: 0, width: 800, height: 600)
        let invalid = TerminalWorkspaceSnapshot(groups: [
            .init(directories: ["/other"], selectedTab: 0, frame: frame)
        ])
        #expect(throws: EncodingError.self) { try JSONEncoder().encode(invalid) }
        store.save(invalid)
        #expect(store.load()?.directoryCandidates == ["/project"])
    }

    @Test
    func damagedRecoveryCanBeReplacedWithoutChangingTheOriginal() {
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = TerminalWorkspaceStore(defaults: defaults)
        defaults.set(unreadable, forKey: key)
        defaults.set(
            ["original": unreadable, "layout": Data([0xFE])],
            forKey: "terminalWorkspace.recovery.v2")
        #expect(store.load() == nil)
        store.save(layout)
        #expect(store.load()?.directoryCandidates == ["/project"])
        #expect(defaults.data(forKey: key) == unreadable)
    }

    @Test
    func aDifferentUnreadableValueDoesNotRestoreStaleTabs() {
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = TerminalWorkspaceStore(defaults: defaults)
        defaults.set(unreadable, forKey: key)
        store.save(layout)
        #expect(store.load()?.directoryCandidates == ["/project"])
        defaults.set(Data([0xFE]), forKey: key)
        #expect(store.load() == nil)
    }

    @Test(arguments: [false, true])
    func normalSavesRetireRecoveryAfterRepairOrRemoval(repaired: Bool) {
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = TerminalWorkspaceStore(defaults: defaults)
        defaults.set(unreadable, forKey: key)
        store.save(layout)
        if repaired {
            defaults.set(Data(#"{"version":1,"directories":["/fixed"]}"#.utf8), forKey: key)
            #expect(store.load()?.directoryCandidates == ["/fixed"])
        } else {
            defaults.removeObject(forKey: key)
            #expect(store.load() == nil)
        }
        store.save(repaired ? layout : nil)
        defaults.set(unreadable, forKey: key)
        #expect(store.load() == nil)
    }
}
