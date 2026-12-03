import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func anExplicitTitleOverridesTheDirectoryUntilCleared() async throws {
        let poll = DirectoryPoll()
        let controller = directoryController(poll: poll)
        let window = try #require(controller.window)
        defer { window.close() }
        controller.open(explicitTitleFixture)
        try await waitFor("first directory poll") { poll.waits == 1 }
        controller.terminal.send(txt: "title\n")
        try await waitFor("explicit title") { window.tab.title == "Logs" }
        try expectCenteredWindowTitle("Logs", in: window)
        controller.open(directoryTitleFixture)
        try await changeDirectory(in: controller)
        poll.release()
        try await waitFor("poll cancellation or completion") { poll.cancelled || poll.waits == 2 }
        #expect(window.tab.title == "Logs")
        #expect(window.tab.toolTip == "Logs")
        #expect(poll.cancelled)

        controller.terminal.send(txt: "clear\n")
        try await waitFor("directory title and resumed polling") {
            window.tab.title == "var" && poll.waits == 2
        }
        try expectCenteredWindowTitle("var", in: window)
        #expect(window.tab.toolTip == "/private/var")
    }

    @Test
    func directoryTitlesPauseWhileTheWindowIsHidden() async throws {
        let plan = directoryTitleFixture
        let poll = DirectoryPoll()
        let controller = directoryController(poll: poll)
        let window = try #require(controller.window)
        defer { window.close() }
        controller.open(plan)
        try await waitFor("the first directory poll") { poll.waits == 1 }
        window.orderOut(nil)
        try #require(!window.isVisible)
        try await waitFor("the hidden poll to cancel") { poll.cancelled }

        try await changeDirectory(in: controller)
        #expect(controller.inheritedLaunchPlan(from: plan).directory == "/private/var")
        #expect(poll.waits == 1)
        #expect(window.title == "tmp")

        window.makeKeyAndOrderFront(nil)
        try await waitFor("a refreshed title and resumed poll after reveal") {
            window.title == "var" && poll.waits == 2
        }
    }

    @Test
    func directoryTitlePollingFollowsTheFocusedSplitPane() async throws {
        let poll = DirectoryPoll()
        let controller = directoryController(poll: poll)
        let window = try #require(controller.window)
        defer { window.close() }
        let plan = directoryTitleFixture
        controller.open(plan)
        let left = controller.terminal
        try await waitFor("the left shell to enter its launch directory") {
            String(decoding: left.getBufferAsData(), as: UTF8.self).contains("directory-ready")
        }
        controller.splitRight(from: plan) { SwiftTermSession(frame: $0) }
        try #require(controller.terminal !== left)
        try await waitFor("a directory poll while the right pane is focused") { poll.waits > 0 }

        try await changeDirectory(in: controller)
        #expect(window.title == "tmp")
        poll.release()
        try await waitFor("the right pane's new directory title") { window.title == "var" }
        #expect(window.tab.title == "var")
        #expect(window.tab.toolTip == "/private/var")

        controller.focusOtherPane()
        #expect(controller.terminal === left)
        #expect(window.title == "tmp")
        #expect(window.tab.toolTip == "/private/tmp")
    }

    @Test
    func directoryTitlesTrackBackgroundTabsInAVisibleGroup() async throws {
        let second = TerminalWindowController()
        let selected = try #require(second.window)
        let poll = DirectoryPoll()
        let controller = directoryController(poll: poll) { $0 === selected }
        let window = try #require(controller.window)
        defer {
            selected.close()
            window.close()
        }
        controller.open(directoryTitleFixture)
        window.addTabbedWindow(selected, ordered: .above)
        second.open(directoryTitleFixture)
        let group = try #require(window.tabGroup)
        try await waitFor("the second tab to appear") {
            group.isTabBarVisible && group.selectedWindow === selected && poll.waits == 1
        }

        try await changeDirectory(in: controller)
        poll.release()
        try await waitFor("background tab directory title") { window.tab.title == "var" }
        #expect(window.tab.toolTip == "/private/var")
        #expect(group.selectedWindow === selected)
    }

    @Test
    func directoryPollingTracksOcclusionOfTheSelectedTab() async throws {
        let poll = DirectoryPoll()
        let occlusion = TestOcclusion()
        let selectedController = TerminalWindowController()
        let selected = try #require(selectedController.window)
        let controller = directoryController(poll: poll) {
            $0 === selected && occlusion.isUnoccluded
        }
        let window = try #require(controller.window)
        defer {
            window.close()
            selected.close()
        }
        controller.open(directoryTitleFixture)
        window.addTabbedWindow(selected, ordered: .above)
        selectedController.open(directoryTitleFixture)
        try await waitFor("the background tab’s first poll") { poll.waits == 1 }

        occlusion.setUnoccluded(false, in: selectedController, window: selected)
        try await waitFor("the occluded group’s poll to cancel") { poll.cancelled }
        try await changeDirectory(in: controller)
        #expect(window.tab.title == "tmp")
        #expect(poll.waits == 1)

        occlusion.setUnoccluded(true, in: selectedController, window: selected)
        try await waitFor("a refreshed background title after reveal") {
            window.tab.title == "var" && poll.waits == 2
        }
    }

    private func directoryController(
        poll: DirectoryPoll, isUnoccluded: @escaping @MainActor (NSWindow) -> Bool = { _ in true }
    ) -> TerminalWindowController {
        TerminalWindowController(
            session: SwiftTermSession(frame: TerminalWindow.defaultContentRect),
            isUnoccluded: isUnoccluded, waitForDirectoryPoll: poll.wait)
    }

    private var directoryTitleFixture: ShellLaunchPlan {
        let script = #"""
            printf 'directory-ready\n'
            IFS= read -r line && cd /private/var || exit
            printf 'directory-changed\n'
            IFS= read -r line
            """#
        return shellFixture(script)
    }

    private var explicitTitleFixture: ShellLaunchPlan {
        let script = #"""
            IFS= read -r line || exit
            printf '\033]0;Logs\007'
            IFS= read -r line && cd /private/var || exit
            printf 'directory-changed\n'
            IFS= read -r line || exit
            printf '\033]0; \007'
            IFS= read -r line
            """#
        return shellFixture(script)
    }

    private func changeDirectory(in controller: TerminalWindowController) async throws {
        controller.terminal.send(txt: "change\n")
        try await waitFor("the shell to change directory") {
            String(decoding: controller.terminal.getBufferAsData(), as: UTF8.self)
                .contains("directory-changed")
        }
    }
}

@MainActor
final class DirectoryPoll {
    private var tick: AsyncStream<Void>.Continuation?
    private(set) var waits = 0
    private(set) var cancelled = false

    func wait() async throws {
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        tick = continuation
        waits += 1
        var iterator = stream.makeAsyncIterator()
        _ = await iterator.next()
        cancelled = Task.isCancelled
        try Task.checkCancellation()
    }

    func release() {
        tick?.finish()
    }
}

@MainActor
private final class TestOcclusion {
    private(set) var isUnoccluded = true

    func setUnoccluded(
        _ isUnoccluded: Bool, in controller: TerminalWindowController, window: NSWindow
    ) {
        self.isUnoccluded = isUnoccluded
        controller.windowDidChangeOcclusionState(
            Notification(name: NSWindow.didChangeOcclusionStateNotification, object: window))
    }
}
