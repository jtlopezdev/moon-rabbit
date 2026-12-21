import AppKit
import AppKitTesting
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func visibleNativeTabTitlesRefreshFromTheTickOrADirectoryReport() async throws {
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
        try expectCenteredWindowTitle("etc", in: secondWindow)
        try await verifyReportedDirectory(in: first, window: firstWindow, visibility: visibility)
    }

    private func verifyReportedDirectory(
        in controller: TerminalWindowController, window: NSWindow,
        visibility: DirectoryTitleVisibility
    ) async throws {
        let terminal = controller.terminal
        let session = try #require(terminal.processDelegate as? SwiftTermSession)
        let recorder = TerminalEventRecorder(session)
        terminal.processDelegate = recorder
        defer { terminal.processDelegate = session }
        try receiveDirectoryBurst("tmp", in: terminal)
        await drainTerminalCallbacks()
        #expect(window.tab.title == "tmp" && window.tab.toolTip == "/private/tmp")
        #expect(window.tabGroup?.selectedWindow !== window)
        #expect(recorder.events == [.directory])

        visibility.eligibleWindow = nil
        try receiveDirectoryBurst("var", in: terminal)
        await drainTerminalCallbacks()
        #expect(window.tab.title == "tmp")
        #expect(recorder.events == [.directory, .directory])
    }

    @Test
    func focusedSplitKeepsItsLocalFolderThroughAnExplicitTitle() async throws {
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

        try await changeDirectory(to: "etc", in: left)
        controller.focusOtherPane()
        #expect(window.tab.title == "etc" && window.tab.toolTip == "/private/etc")
        controller.focusOtherPane()
        #expect(controller.terminal === right)
        // Keep the folders distinct even if AppKit refreshes the active title during delivery.
        try receiveDirectoryBurst("etc", in: left)
        await drainTerminalCallbacks()
        #expect(window.tab.title == "var" && window.tab.toolTip == "/private/var")
        try await verifyExplicitTitle(in: window, terminal: right, poll: poll)
    }

    @Test
    func inactiveDirectoryReportSamplesOnlyTheReportingPane() async throws {
        let left = CompositionSession(frame: .zero)
        let right = CompositionSession(frame: .zero)
        let controller = TerminalWindowController(session: left)
        let window = try #require(controller.terminalWindow)
        defer { window.close() }
        let host = try AppKitHost(window: window)
        defer { host.close() }
        left.launch(directoryTitleFixture)
        controller.split(.right, plan: directoryTitleFixture) { _ in right }
        try #require(controller.activePane.session === right)
        right.directory = "/private/var"
        right.onEvent?(.titleChanged(""))
        await drainTerminalCallbacks()
        try #require(window.tab.title == "var")

        let leftReads = left.directoryReads
        let rightReads = right.directoryReads
        left.directory = "/private/etc"
        right.directory = "/private/tmp"
        left.onEvent?(.directoryReported)
        #expect(left.directoryReads == leftReads + 1)
        #expect(right.directoryReads == rightReads)
        #expect(window.tab.title == "var" && window.tab.toolTip == "/private/var")
        try host.checkIsolation()
    }

    func receiveDirectoryBurst(_ folder: String, in terminal: LocalProcessTerminalView)
        throws
    {
        terminal.send(txt: "report-\(folder)\n")
        try whileHoldingMainActor("the directory report to parse before UI delivery") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows)
                .contains { $0.hasPrefix("reported:/private/\(folder)") }
        }
    }

    private func verifyExplicitTitle(
        in window: NSWindow, terminal: LocalProcessTerminalView, poll: DirectoryPoll
    ) async throws {
        terminal.send(txt: "title\n")
        try await waitFor("explicit title") { window.tab.title == "Logs" }
        try expectCenteredWindowTitle("Logs", in: window)
        try receiveDirectoryBurst("etc", in: terminal)
        await drainTerminalCallbacks()
        #expect(window.tab.title == "Logs" && window.tab.toolTip == "/private/etc")
        try await changeDirectory(to: "tmp", in: terminal)
        try await poll.advance()
        #expect(window.tab.title == "Logs" && window.tab.toolTip == "/private/tmp")

        terminal.send(txt: "clear\n")
        try await waitFor("the current directory to replace the explicit title") {
            window.tab.title == "tmp"
        }
        try expectCenteredWindowTitle("tmp", in: window)
        #expect(window.tab.toolTip == "/private/tmp")
    }

    private func directoryApp(
        poll: DirectoryPoll, visibility: DirectoryTitleVisibility
    ) -> AppFixture {
        AppFixture(
            directoryTitleFixture,
            directoryTitlePolling: TerminalDirectoryTitlePolling(
                wait: poll.wait, isUnoccluded: { $0 === visibility.eligibleWindow }))
    }

    var directoryTitleFixture: ShellLaunchPlan {
        shellFixture(
            #"""
            printf 'ready:%s\n' "$PWD"
            while IFS= read -r action; do
                case "$action" in
                    tmp|var|etc) cd "/private/$action" || exit 1; printf 'changed:%s\n' "$PWD" ;;
                    report-*)
                        cd "/private/${action#report-}" || exit 1
                        i=0
                        while [ "$i" -lt 40 ]; do
                            printf '\033]7;file://remote.invalid/wrong\007'
                            i=$((i + 1))
                        done
                        printf '\rreported:%s\n' "$PWD" ;;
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
