import AppKit
import Carbon.HIToolbox
import SwiftTerm
import Testing

@testable import MoonRabbit

@MainActor
@Suite(.serialized)
struct TerminalWindowTests {
    @Test
    func forwardsEachF8PressOnce() async throws {
        let app = AppFixture(
            shellFixture(
                #"""
                /bin/stty -echo icanon icrnl || exit 1
                printf '\033[>3ukeys-ready\n'
                IFS= read -r keys || exit 1
                bytes=$(printf '%s' "$keys" | /usr/bin/od -An -v -tx1 | /usr/bin/tr -d '[:space:]')
                printf 'keys=<%s>\n' "$bytes"
                """#))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        try await waitFor("key fixture") { transcript(controller).contains("keys-ready") }
        let key = String(try #require(UnicodeScalar(NSF8FunctionKey)))
        for _ in 0..<2 {
            try app.type(
                key, keyCode: UInt16(kVK_F8), in: controller.terminal, modifiers: .function)
        }
        try app.type("\r", keyCode: UInt16(kVK_Return), in: controller.terminal)
        try await waitFor("key report") { transcript(controller).contains("keys=<") }
        #expect(transcript(controller).contains("keys=<1b5b31397e1b5b31397e>"))
    }

    @Test
    func sendsAppKitKeyboardInputAndPreservesOutputAndExitTitle() async throws {
        let app = AppFixture(
            shellFixture(
                #"""
                stty -echo || exit 1
                printf '\033]0;Fixture\007ready\n'
                IFS= read -r line || exit 1
                printf 'received:%s\n' "$line"
                """#))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        try await waitFor("shell prompt and title") {
            transcript(controller).contains("ready") && controller.window?.title == "Fixture"
        }
        #expect(controller.window?.tab.title == "Fixture")
        try app.type("o", keyCode: 31, in: controller.terminalView)
        try app.type("k", keyCode: 40, in: controller.terminalView)
        try app.type("\r", keyCode: 36, in: controller.terminalView)
        let exitTitle = "Moon Rabbit — Shell exited"
        try await waitFor("shell exit") { controller.window?.title == exitTitle }
        controller.simulateTerminalTitle("")
        #expect(controller.window?.tab.title == exitTitle)
        #expect(transcript(controller).split(whereSeparator: \.isNewline).contains("received:ok"))
        #expect(controller.window?.isVisible == true)
        let fallback = shellFixture("")
        #expect(controller.inheritedLaunchPlan(from: fallback) == fallback)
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
        let window = try #require(controller.window)
        window.setContentSize(NSSize(width: 1_000, height: 640))
        controller.terminal.layoutSubtreeIfNeeded()
        controller.terminal.send(txt: "measure\n")
        try await waitFor("resized PTY") { reportedSize("after:", in: controller) != nil }
        let after = try #require(reportedSize("after:", in: controller))
        #expect(after != before)
        #expect(transcript(controller).contains("directory:/private/tmp"))
    }

    @Test
    func newTabStartsItsChildAtTheLaidOutPTYSize() async throws {
        let app = AppFixture(
            shellFixture("printf 'initial-size:'; /bin/stty size; IFS= read -r line"))
        defer { app.close() }
        let firstWindow = try #require(app.delegate.controllers.first?.window)
        try app.press("t", keyCode: 17, in: firstWindow)
        try #require(app.delegate.controllers.count == 2)
        let tab = try #require(app.delegate.controllers.last)
        let window = try #require(tab.window)
        #expect(firstWindow.tabGroup?.selectedWindow === window)
        try await waitFor("the new tab's initial PTY size") {
            reportedSize("initial-size:", in: tab) != nil
        }
        let size = tab.terminal.terminalDimensions
        #expect(size.rows > 0 && size.cols > 0)
        #expect(reportedSize("initial-size:", in: tab) == "\(size.rows) \(size.cols)")
    }

    @Test
    func closingTheWindowStopsTheShell() async throws {
        let controller = TerminalWindowController()
        controller.open(shellFixture("printf 'waiting\\n'; IFS= read -r line"))
        defer { controller.closeSession() }
        try await waitFor("running child") { transcript(controller).contains("waiting") }
        #expect(controller.terminal.process.running)
        controller.window?.close()
        try await waitFor("child cleanup") { !controller.terminal.process.running }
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

    private func transcript(_ controller: TerminalWindowController) -> String {
        String(decoding: controller.terminal.getBufferAsData(), as: UTF8.self)
    }

    private func reportedSize(
        _ prefix: String, in controller: TerminalWindowController
    ) -> Substring? {
        transcript(controller).split(whereSeparator: \.isNewline)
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
        let app = AppFixture(directoryFixture(updateDirectory))
        defer { app.close() }
        let source = try #require(app.delegate.controllers.first)
        let sourceWindow = try #require(source.window)
        try await waitFor("initial shell") { transcript(source).contains("directory:/private/tmp") }
        #expect(sourceWindow.tab.title == "tmp")
        source.terminal.send(txt: "change\n")
        try await waitFor("new directory") { transcript(source).contains("directory-ready") }
        try app.press("t", keyCode: 17, in: sourceWindow)
        try #require(app.delegate.controllers.count == 2)
        let tab = try #require(app.delegate.controllers.last)
        let tabWindow = try #require(tab.window)
        #expect(tabWindow.tab.title == "var")
        #expect(sourceWindow.tabGroup?.windows.contains(tabWindow) == true)
        #expect(sourceWindow.tabGroup?.selectedWindow === tabWindow)
        try await waitFor("inherited directory") {
            transcript(tab).contains("directory:/private/var")
        }
        tabWindow.performClose(nil)
        try await waitFor("closed tab shell") { !tab.terminal.process.running }
        #expect(app.delegate.controllers.count == 1)
        #expect(source.terminal.process.running)
    }

    @Test
    func newWindowIsIndependentAndAppQuitStopsBothShells() async throws {
        let app = AppFixture(directoryFixture("cd /private/var"))
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first)
        let firstWindow = try #require(first.window)
        try await waitFor("first shell") { transcript(first).contains("directory:/private/tmp") }
        first.terminal.send(txt: "change\n")
        try await waitFor("directory change") { transcript(first).contains("directory-ready") }
        try app.press("n", keyCode: 45, in: firstWindow)
        try #require(app.delegate.controllers.count == 2)
        let second = try #require(app.delegate.controllers.last)
        let secondWindow = try #require(second.window)
        #expect(firstWindow.tabGroup?.windows.contains(secondWindow) != true)
        try await waitFor("second shell") { transcript(second).contains("directory:/private/tmp") }
        #expect(app.delegate.applicationShouldTerminateAfterLastWindowClosed(app.application))
        app.delegate.applicationWillTerminate(
            Notification(name: NSApplication.willTerminateNotification, object: app.application))
        try await waitFor("quit cleanup") {
            !first.terminal.process.running && !second.terminal.process.running
        }
    }

    @Test
    func findShortcutSearchesScrollback() async throws {
        let needle = "scrollback-needle"
        let app = AppFixture(findFixture(needle))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let terminal = controller.terminal
        try await waitFor("scrollback fixture") { transcript(controller).contains("search-ready") }
        let content = try #require(terminal.terminalContentSnapshot(region: .all))
        #expect(content.liveTopRow > 2)
        try app.press("f", keyCode: 3, in: window)
        let bar = try #require(terminal.subviews.compactMap { $0 as? any TerminalFindBar }.first)
        #expect(!bar.isHidden)
        terminal.clearSearch()
        bar.searchText = needle
        bar.findBarDelegate?.findBarSearchTextChanged(bar)
        #expect(terminal.getSelection() == needle)
        let summary = terminal.searchMatchSummary(needle)
        #expect(summary.total == 3)
        #expect(summary.index == 1)

        try app.press("g", keyCode: 5, in: window)
        #expect(terminal.searchMatchSummary(needle).index == 2)
        try app.press("G", keyCode: 5, in: window, modifiers: [.command, .shift])
        #expect(terminal.searchMatchSummary(needle).index == 1)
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
