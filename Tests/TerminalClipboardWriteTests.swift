import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func clipboardWritesFollowTheFocusedSplitPane() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let app = AppFixture(clipboardWriteFixture()) { frame in
            SwiftTermSession(
                frame: frame, clipboardPasteboard: pasteboard, isClipboardTarget: { _ in true })
        }
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let left = controller.terminal
        let right = try app.splitRight(in: controller)

        try await requestClipboardWrite("right", from: right)
        #expect(pasteboard.string(forType: .string) == "right")
        try await requestClipboardWrite("left-away", from: left)
        #expect(pasteboard.string(forType: .string) == "right")

        controller.focusOtherPane()
        try #require(controller.terminal === left)
        try await requestClipboardWrite("left", from: left)
        #expect(pasteboard.string(forType: .string) == "left")
        try await requestClipboardWrite("right-away", from: right)
        #expect(pasteboard.string(forType: .string) == "left")
    }

    @Test
    func nonKeyWindowRejectsProgrammaticWritesWithoutDisablingCopy() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        try #require(pasteboard.setString("original", forType: .string))
        let app = AppFixture(clipboardWriteFixture()) { frame in
            SwiftTermSession(
                frame: frame, clipboardPasteboard: pasteboard, isClipboardTarget: { _ in false })
        }
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let terminal = controller.terminal
        try #require(window.firstResponder === terminal)

        try await requestClipboardWrite("nonkey", from: terminal)
        #expect(pasteboard.string(forType: .string) == "original")

        window.makeKeyAndOrderFront(nil)
        terminal.setSelectionRange(
            start: Position(col: 0, row: 0), end: Position(col: "write-ready".count, row: 0))
        try #require(terminal.getSelection() == "write-ready")
        try copyThroughMenu(in: window, app: app)
        #expect(pasteboard.string(forType: .string) == "write-ready")
    }

    @Test
    func closingSessionRevokesQueuedClipboardWritesWhileChildIsStillRunning() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let app = AppFixture(clipboardWriteFixture(ignoresTermination: true)) { frame in
            SwiftTermSession(
                frame: frame, clipboardPasteboard: pasteboard, isClipboardTarget: { _ in true })
        }
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let terminal = controller.terminal
        defer {
            if terminal.process.running { terminal.send(txt: "exit\n") }
        }
        try await requestClipboardWrite("original", from: terminal)
        try #require(pasteboard.string(forType: .string) == "original")
        let shell = terminal.process.shellPid
        try queueClipboardWrite("stale", from: terminal)

        controller.closeSession()
        try #require(terminal.process.running && shell > 0 && terminal.process.shellPid == shell)
        try #require(window.firstResponder === terminal && controller.terminal === terminal)
        await drainTerminalCallbacks()
        #expect(pasteboard.string(forType: .string) == "original")

        terminal.send(txt: "exit\n")
        try await waitFor("the clipboard fixture to exit") { !terminal.process.running }
    }

    private func copyThroughMenu(in window: NSWindow, app: AppFixture) throws {
        let edit = try #require(app.application.mainMenu?.item(withTitle: "Edit")?.submenu)
        let copy = try #require(edit.item(withTitle: "Copy"))
        #expect(copy.keyEquivalent == "c" && copy.keyEquivalentModifierMask == .command)
        let action = try #require(copy.action)
        let responder = try #require(window.firstResponder)
        // Route to the pane's responder even if the test host is in the background.
        try #require(app.application.sendAction(action, to: responder, from: copy))
    }

    private func clipboardWriteFixture(ignoresTermination: Bool = false) -> ShellLaunchPlan {
        let script =
            #"""
            /bin/stty -echo || exit 1
            printf 'write-ready\n'
            while IFS= read -r payload; do
                [ "$payload" != exit ] || exit 0
                printf '\033]52;c;%s\033\\write-sent:%s\n' "$payload" "$payload"
            done
            """#
        return shellFixture(ignoresTermination ? "trap '' TERM\n\(script)" : script)
    }

    private func requestClipboardWrite(_ text: String, from terminal: LocalProcessTerminalView)
        async throws
    {
        try await waitFor("clipboard writer to start") {
            clipboardWriteOutput(terminal).contains("write-ready")
        }
        let marker = sendClipboardWrite(text, from: terminal)
        try await waitFor("child's OSC 52 write followed by its output marker") {
            clipboardWriteOutput(terminal).contains(marker)
        }
        // The parser enqueues the OSC 52 callback before publishing the marker.
        await drainTerminalCallbacks()
    }

    private func sendClipboardWrite(_ text: String, from terminal: LocalProcessTerminalView)
        -> String
    {
        let payload = Data(text.utf8).base64EncodedString()
        terminal.send(txt: "\(payload)\n")
        return "write-sent:\(payload)\n"
    }

    private func queueClipboardWrite(_ text: String, from terminal: LocalProcessTerminalView) throws
    {
        let marker = sendClipboardWrite(text, from: terminal)
        try whileHoldingMainActor("the child's write to queue before close") {
            clipboardWriteOutput(terminal).contains(marker)
        }
    }

    private func clipboardWriteOutput(_ terminal: LocalProcessTerminalView) -> String {
        String(decoding: terminal.getBufferAsData(), as: UTF8.self)
    }
}
