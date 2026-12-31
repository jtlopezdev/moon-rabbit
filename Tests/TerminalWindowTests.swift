@testable import MoonRabbit

@MainActor
@Suite(.serialized, FixtureScope())
struct TerminalWindowTests {
    @Test
    func sendsAppKitKeyboardInputAndPreservesOutputAndExitTitle() async throws {
        let (app, controller) = try AppFixture(
            shellFixture(
                #"""
                stty -echo || exit 1
                printf '\033]0;Fixture\007ready\n'
                IFS= read -r line || exit 1
                printf 'received:%s\n' "$line"
                """#)
        ).openController()
        try await eventually(
            controller.terminal.transcript.contains("ready")
                && controller.window?.title == "Fixture")
        #expect(controller.window?.tab.title == "Fixture")
        try app.type(.o, .k, .enter, in: controller.terminalView)
        let exitTitle = "Moon Rabbit — Shell exited"
        try await waitFor("shell exit") { controller.window?.title == exitTitle }
        controller.simulateTerminalTitle("")
        #expect(controller.window?.tab.title == exitTitle)
        #expect(
            controller.terminal.transcript.split(whereSeparator: \.isNewline).contains(
                "received:ok"))
        #expect(controller.window?.isVisible == true)
        #expect(controller.directoryForNewShell() == nil)
    }

    @Test
    func forwardsWindowResizeAndStartsInTheRequestedDirectory() async throws {
        let controller = TerminalWindowController()
        defer { controller.window?.close() }
        controller.open(
            shellFixture(
                #"""
                printf 'before:'; stty size
                printf 'directory:%s\n' "$PWD"
                IFS= read -r line
                printf 'after:'; stty size
                """#))
        try await waitFor("initial PTY size") { reportedSize("before:", in: controller) != nil }
        let before = try #require(reportedSize("before:", in: controller))
        try #require(controller.window).setContentSize(NSSize(width: 1_000, height: 640))
        controller.terminal.layoutSubtreeIfNeeded()
        controller.terminal.send(txt: "measure\n")
        try await waitFor("resized PTY") { reportedSize("after:", in: controller) != nil }
        let after = try #require(reportedSize("after:", in: controller))
        #expect(after != before)
        #expect(controller.terminal.transcript.contains("directory:/private/tmp"))
    }

    @Test
    func newTabStartsItsChildAtTheLaidOutPTYSize() async throws {
        let app = AppFixture(
            shellFixture("printf 'initial-size:'; /bin/stty size; IFS= read -r line")
        ).scoped()
        let firstWindow = try #require(app.delegate.controllers.first?.window)
        let tab = try app.open(.newTab, in: firstWindow, expecting: 2)
        let window = try #require(tab.window)
        #expect(firstWindow.tabGroup?.selectedWindow === window)
        try await eventually(reportedSize("initial-size:", in: tab) != nil)
        let size = tab.terminal.terminalDimensions
        #expect(tab.terminal.displayedRevision != nil)
        #expect(size.rows > 0 && size.cols > 0)
        #expect(reportedSize("initial-size:", in: tab) == "\(size.rows) \(size.cols)")
    }

    @Test
    func closingTheWindowStopsTheShell() async throws {
        let controller = TerminalWindowController()
        controller.open(.prompt("'waiting\\n'"))
        defer { controller.closeSession() }
        try await expectOutput("waiting", in: controller.terminal.transcript)
        #expect(controller.terminal.process.running)
        #expect(controller.terminal.onInput != nil)
        controller.window?.close()
        try await waitFor("child and renderer cleanup") {
            !controller.terminal.process.running && controller.terminal.onInput == nil
        }
        controller.closeSession()
        controller.open(shellFixture("printf 'reopened\\n'"))
        #expect(!controller.terminal.process.running)
        #expect(controller.window?.isVisible != true)
    }

    @Test
    func reportsFailureAndKeepsTheWindow() {
        let controller = TerminalWindowController()
        controller.showWindow(nil)
        defer { controller.window?.close() }
        controller.simulateLaunchFailure()
        #expect(controller.window?.title == "Moon Rabbit — Shell launch failed")
        #expect(controller.window?.isVisible == true)
    }

    private func reportedSize(
        _ prefix: String, in controller: TerminalWindowController
    ) -> Substring? {
        controller.terminal.transcript.split(whereSeparator: \.isNewline)
            .first { line in
                line.hasPrefix(prefix)
                    && line.dropFirst(prefix.count).split(separator: " ").count == 2
            }.map { $0.dropFirst(prefix.count) }
    }
}

extension TerminalWindowTests {
    @Test(arguments: [
        "cd /private/var",
        #"cd /private/var; printf '\033]7;file://localhost/private/tmp\007'"#,
    ])
    func newTabInheritsTheActiveLocalDirectory(_ updateDirectory: String) async throws {
        let (app, source, sourceWindow) = try AppFixture(
            directoryFixture(updateDirectory),
            directoryTitlePolling: .init(isUnoccluded: { _ in true })
        ).openWindow()
        try await waitFor("the shell and its native directory title to become ready") {
            source.terminal.transcript.contains("directory:/private/tmp")
                && sourceWindow.tab.title == "tmp"
        }
        source.terminal.send(txt: "change\n")
        try await expectOutput("directory-ready", in: source.terminal.transcript)
        let tab = try app.open(.newTab, in: sourceWindow, expecting: 2)
        let tabWindow = try #require(tab.window)
        #expect(tabWindow.tab.title == "var")
        #expect(sourceWindow.tabGroup?.windows.contains(tabWindow) == true)
        #expect(sourceWindow.tabGroup?.selectedWindow === tabWindow)
        try await expectOutput("directory:/private/var", in: tab.terminal.transcript)
        tabWindow.performClose(nil)
        try await waitFor("closed tab shell") { !tab.terminal.process.running }
        #expect(app.delegate.controllers.count == 1)
        #expect(source.terminal.process.running)
    }

    @Test
    func newWindowIsIndependentAndAppQuitStopsBothShells() async throws {
        let (app, first, firstWindow) = try AppFixture(directoryFixture("cd /private/var"))
            .openWindow()
        try await expectOutput("directory:/private/tmp", in: first.terminal.transcript)
        first.terminal.send(txt: "change\n")
        try await expectOutput("directory-ready", in: first.terminal.transcript)
        let second = try app.open(.newWindow, in: firstWindow, expecting: 2)
        let secondWindow = try #require(second.window)
        #expect(firstWindow.tabGroup?.windows.contains(secondWindow) != true)
        try await expectOutput("directory:/private/tmp", in: second.terminal.transcript)
        #expect(app.delegate.applicationShouldTerminateAfterLastWindowClosed(app.application))
        app.delegate.applicationWillTerminate(
            Notification(name: NSApplication.willTerminateNotification, object: app.application))
        try await eventually(!first.terminal.process.running && !second.terminal.process.running)
    }

    @Test
    func findShortcutSearchesScrollback() async throws {
        let needle = "q"
        let (app, controller, window) = try AppFixture(findFixture(needle)).openWindow()
        let terminal = controller.terminal
        try await expectOutput("search-ready", in: controller.terminal.transcript)
        try #require(terminal.session.machine.historyCount > 2)
        try app.press(.find, in: window)
        let bar = try activeFindBar(in: terminal)
        #expect(!bar.isHidden)
        let editor = try #require(window.firstResponder as? NSTextView)
        editor.selectAll(nil)
        try app.type(needle, keyCode: 12, in: editor)
        let row = try await selectedHistoryRow(in: terminal, needle: needle)
        #expect(row == 0)
        try app.press("g", keyCode: 5, in: window)
        #expect(try await selectedHistoryRow(in: terminal, needle: needle) == (row + 1) % 3)
        try app.press("G", keyCode: 5, in: window, modifiers: [.command, .shift])
        #expect(try await selectedHistoryRow(in: terminal, needle: needle) == row)
    }

    private func selectedHistoryRow(in terminal: PrismTerminalView, needle: String) async throws
        -> Int
    {
        try await terminal.waitForFind()
        try #require(terminal.selectedPlainText == needle)
        let machine = terminal.session.machine
        let top = machine.historyCount - machine.scrolledBack
        let row = top + terminal.accessibilityInsertionPointLineNumber()
        #expect((0..<3).contains(row))
        return row
    }

    private func findFixture(_ needle: String) -> ShellLaunchPlan {
        shellFixture(
            """
            printf '%s\\n' '\(needle)' '\(needle)' '\(needle)'
            i=0; while [ "$i" -lt 100 ]; do printf 'padding\\n'; i=$((i + 1)); done
            printf 'search-ready\\n'
            IFS= read -r line
            """)
    }

    private func directoryFixture(_ updateDirectory: String) -> ShellLaunchPlan {
        shellFixture(
            """
            printf 'directory:%s\\n' "$PWD"
            IFS= read -r line || exit
            \(updateDirectory)
            printf 'directory-ready\\n'
            IFS= read -r line
            """)
    }
}
