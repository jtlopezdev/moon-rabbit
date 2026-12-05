import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func oneDirectoryTickRefreshesBothVisibleNativeTabTitles() async throws {
        let poll = DirectoryPoll()
        let visibility = DirectoryTitleVisibility()
        let app = directoryApp(poll: poll, visibility: visibility)
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first)
        let firstWindow = try #require(first.window)
        try await waitFor("the initial directory wait") { poll.waits == 1 }
        try await waitForDirectoryOutput("ready:/private/tmp", in: first.terminal)
        try app.press("t", keyCode: 17, in: firstWindow)
        let second = try #require(app.delegate.controllers.last)
        let secondWindow = try #require(second.window)
        let group = try #require(firstWindow.tabGroup)
        try await waitFor("the two native tab titles to be visible") {
            group.isTabBarVisible && group.selectedWindow === secondWindow
        }

        try await changeDirectory(to: "var", in: first.terminal)
        try await changeDirectory(to: "etc", in: second.terminal)
        #expect(firstWindow.tab.title == "tmp" && secondWindow.tab.title == "tmp")
        #expect(poll.waits == 1 && poll.pending == 1)
        visibility.eligibleWindow = secondWindow
        try await poll.advance()
        #expect(firstWindow.tab.title == "var" && firstWindow.tab.toolTip == "/private/var")
        #expect(secondWindow.tab.title == "etc" && secondWindow.tab.toolTip == "/private/etc")
        #expect(group.selectedWindow === secondWindow)
        try expectCenteredWindowTitle("etc", in: secondWindow)
    }

    @Test
    func directoryTickFollowsTheFocusedSplitAndRespectsExplicitTitles() async throws {
        let poll = DirectoryPoll()
        let visibility = DirectoryTitleVisibility()
        let app = directoryApp(poll: poll, visibility: visibility)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let left = controller.terminal
        try await waitFor("the initial directory wait") { poll.waits == 1 }
        try await waitForDirectoryOutput("ready:/private/tmp", in: left)
        let right = try app.splitRight(in: controller)
        try await changeDirectory(to: "var", in: right)
        #expect(window.tab.title == "tmp")
        visibility.eligibleWindow = window
        try await poll.advance()
        #expect(window.tab.title == "var" && window.tab.toolTip == "/private/var")

        controller.focusOtherPane()
        #expect(controller.terminal === left)
        #expect(window.tab.title == "tmp" && window.tab.toolTip == "/private/tmp")
        controller.focusOtherPane()
        #expect(controller.terminal === right)
        try await verifyExplicitTitle(in: window, terminal: right, poll: poll)
    }

    private func verifyExplicitTitle(
        in window: NSWindow, terminal: LocalProcessTerminalView, poll: DirectoryPoll
    ) async throws {
        terminal.send(txt: "title\n")
        try await waitFor("explicit title") { window.tab.title == "Logs" }
        try expectCenteredWindowTitle("Logs", in: window)
        try await changeDirectory(to: "etc", in: terminal)
        try await poll.advance()
        #expect(window.tab.title == "Logs" && window.tab.toolTip == "Logs")

        terminal.send(txt: "clear\n")
        try await waitFor("the current directory to replace the explicit title") {
            window.tab.title == "etc"
        }
        try expectCenteredWindowTitle("etc", in: window)
        #expect(window.tab.toolTip == "/private/etc")
    }

    private func directoryApp(
        poll: DirectoryPoll, visibility: DirectoryTitleVisibility
    ) -> AppFixture {
        AppFixture(
            directoryTitleFixture,
            directoryTitlePolling: TerminalDirectoryTitlePolling(
                wait: poll.wait, isUnoccluded: { $0 === visibility.eligibleWindow }))
    }

    private var directoryTitleFixture: ShellLaunchPlan {
        shellFixture(
            #"""
            printf 'ready:%s\n' "$PWD"
            while IFS= read -r action; do
                case "$action" in
                    var|etc) cd "/private/$action" || exit 1; printf 'changed:%s\n' "$PWD" ;;
                    title) printf '\033]0;Logs\007' ;;
                    clear) printf '\033]0; \007' ;;
                esac
            done
            """#)
    }

    private func changeDirectory(to folder: String, in terminal: LocalProcessTerminalView)
        async throws
    {
        terminal.send(txt: "\(folder)\n")
        try await waitForDirectoryOutput("changed:/private/\(folder)", in: terminal)
    }

    private func waitForDirectoryOutput(_ expected: String, in terminal: LocalProcessTerminalView)
        async throws
    {
        try await waitFor("the shell to report \(expected)") {
            String(decoding: terminal.getBufferAsData(), as: UTF8.self).contains(expected)
        }
    }
}

@MainActor
private final class DirectoryTitleVisibility {
    weak var eligibleWindow: NSWindow?
}

@MainActor
final class DirectoryPoll {
    private var tick: AsyncStream<Void>.Continuation?
    private(set) var waits = 0
    private(set) var pending = 0
    private(set) var cancellations = 0

    func wait() async throws {
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        tick = continuation
        waits += 1
        pending += 1
        defer { pending -= 1 }
        var iterator = stream.makeAsyncIterator()
        _ = await iterator.next()
        if Task.isCancelled { cancellations += 1 }
        try Task.checkCancellation()
    }

    func advance() async throws {
        let previousWaits = waits
        tick?.finish()
        try await waitFor("the shared poll to wait for its next tick") { waits > previousWaits }
        #expect(waits == previousWaits + 1 && pending == 1)
    }
}
