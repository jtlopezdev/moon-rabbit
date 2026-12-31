import AppKitTesting
import SwiftTerm

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func directoryTitlesAfterTick(split: Bool) async throws {
        let poll = DirectoryPoll()
        let fixture = AppFixture(
            directoryTitleFixture,
            directoryTitlePolling: .init(
                wait: poll.wait, isUnoccluded: { $0 === poll.eligibleWindow }))
        let (app, first, window) = try fixture.openWindow()
        let left = first.terminal
        try await eventually(poll.waits, equals: 1)
        try await expectOutput("ready:/private/tmp", in: left.transcript)
        let right =
            split ? try app.splitRight(in: first) : try await addDirectoryTab(in: app, to: first)
        let active = try #require(right.window)
        try await changeDirectory(to: split ? "var" : "etc", in: right)
        #expect(window.tab.title == "tmp" && active.tab.title == "tmp")
        #expect(poll.waits == 1 && poll.pending == 1)
        try await poll.refresh(active)
        #expect(window.tab.title == "var" && window.tab.toolTip == "/private/var")
        if split {
            try await checkSplitReports(in: first, left: left, right: right, poll: poll)
        } else {
            #expect(active.tab.title == "etc" && active.tab.toolTip == "/private/etc")
            try active.expectCenteredWindowTitle("etc")
            try await verifyReportedDirectory(in: first, window: window, poll: poll)
        }
    }

    private func addDirectoryTab(in app: AppFixture, to first: TerminalWindowController)
        async throws -> LocalProcessTerminalView
    {
        let window = try #require(first.window)
        let second = try app.open(.newTab, in: window)
        let tab = try #require(second.window)
        let group = try #require(window.tabGroup)
        try await eventually(group.isTabBarVisible && group.selectedWindow === tab)
        try await changeDirectory(to: "var", in: first.terminal)
        try #require(second.terminal.window === tab)
        return second.terminal
    }

    private func verifyReportedDirectory(
        in controller: TerminalWindowController, window: NSWindow,
        poll: DirectoryPoll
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

        poll.eligibleWindow = nil
        try receiveDirectoryBurst("var", in: terminal)
        await drainTerminalCallbacks()
        #expect(window.tab.title == "tmp")
        #expect(recorder.events == [.directory, .directory])
    }

    private func checkSplitReports(
        in controller: TerminalWindowController, left: LocalProcessTerminalView,
        right: LocalProcessTerminalView, poll: DirectoryPoll
    ) async throws {
        let window = try #require(controller.window)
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
        let window = try #require(controller.terminalWindow).scoped()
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
            terminal.visibleLines.contains { $0.hasPrefix("reported:/private/\(folder)") }
        }
    }

    private func verifyExplicitTitle(
        in window: NSWindow, terminal: LocalProcessTerminalView, poll: DirectoryPoll
    ) async throws {
        try await terminal.sendLine("title", until: window.tab.title == "Logs")
        try window.expectCenteredWindowTitle("Logs")
        try receiveDirectoryBurst("etc", in: terminal)
        await drainTerminalCallbacks()
        #expect(window.tab.title == "Logs" && window.tab.toolTip == "/private/etc")
        try await changeDirectory(to: "tmp", in: terminal)
        try await poll.advance()
        #expect(window.tab.title == "Logs" && window.tab.toolTip == "/private/tmp")

        try await terminal.sendLine("clear", until: window.tab.title == "tmp")
        try window.expectCenteredWindowTitle("tmp")
        #expect(window.tab.toolTip == "/private/tmp")
    }

    private func changeDirectory(to folder: String, in terminal: LocalProcessTerminalView)
        async throws
    {
        try await terminal.sendLine(
            folder, until: terminal.transcript.contains("changed:/private/\(folder)"))
    }
}

@MainActor
final class DirectoryPoll {
    weak var eligibleWindow: NSWindow?

    func refresh(_ window: NSWindow) async throws {
        eligibleWindow = window
        try await advance()
    }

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

let directoryTitleFixture = shellFixture(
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
