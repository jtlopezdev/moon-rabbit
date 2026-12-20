import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func nativePasteConfirmsCarriageReturnOnlyInOrdinaryMode(bracketed: Bool) async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        try #require(pasteboard.setString("alpha\rbeta", forType: .string))
        let app = AppFixture(nativePasteFixture(bracketed: bracketed)) { frame in
            SwiftTermSession(
                frame: frame, clipboardPasteboard: pasteboard, isClipboardTarget: { _ in true })
        }
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let terminal = controller.terminal
        window.makeKeyAndOrderFront(nil)
        try await expectPasteOutput("native-paste-ready", in: terminal)
        try #require(terminal.terminalInputStateSnapshot()?.bracketedPasteMode == bracketed)

        try pasteThroughMenu(in: window, app: app)
        if !bracketed {
            try await answerClipboardPrompt(.paste, allow: true, in: window)
        }
        #expect(window.attachedSheet == nil)
        try await expectOnlyOnePaste(in: terminal)
    }

    @Test
    func nativePasteUsesTheHostsAdditionalApprovalAndConsumesItsReplyOnce() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        try #require(pasteboard.setString("alpha\rbeta", forType: .string))
        let app = AppFixture(nativePasteFixture(bracketed: true)) { frame in
            SwiftTermSession(frame: frame, clipboardPasteboard: pasteboard)
        }
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let terminal = controller.terminal
        try await expectPasteOutput("native-paste-ready", in: terminal)
        var requests = 0
        terminal.textPasteApproval = (
            requirements: { _ in (bracketed: true, unbracketed: false) },
            confirm: { text, reply in
                #expect(text == "alpha\rbeta")
                requests += 1
                reply(true)
                reply(true)
            }
        )

        try pasteThroughMenu(in: window, app: app)
        #expect(requests == 1)
        try await expectOnlyOnePaste(in: terminal)
    }

    private func expectOnlyOnePaste(in terminal: LocalProcessTerminalView) async throws {
        try await expectPasteOutput("native-paste-matched", in: terminal)
        terminal.send(txt: "!")
        try await expectPasteOutput("native-paste-once", in: terminal)
    }

    func pasteThroughMenu(in window: NSWindow, app: AppFixture) throws {
        let edit = try #require(app.application.mainMenu?.item(withTitle: "Edit")?.submenu)
        let paste = try #require(edit.item(withTitle: "Paste"))
        #expect(paste.keyEquivalent == "v" && paste.keyEquivalentModifierMask == .command)
        let action = try #require(paste.action)
        let responder = try #require(window.firstResponder)
        let controller = try #require(window.windowController as? TerminalWindowController)
        try #require(responder === controller.terminalView)
        // Use the pane's responder when the test host is in the background.
        try #require(app.application.sendAction(action, to: responder, from: paste))
    }

    private func nativePasteFixture(bracketed: Bool) -> ShellLaunchPlan {
        let mode = bracketed ? #"\033[?2004h"# : ""
        let expected = bracketed ? #"\033[200~alpha\rbeta\033[201~"# : #"alpha\rbeta"#
        return shellFixture(
            #"""
            /bin/stty -echo -icanon -icrnl min 1 time 0 || exit 1
            expected=$(printf '\#(expected)')
            printf '\#(mode)native-paste-ready\r\n'
            actual=$(/bin/dd bs=1 count="${#expected}" 2>/dev/null)
            [ "$actual" = "$expected" ] || exit 2
            printf 'native-paste-matched\r\n'
            actual=$(/bin/dd bs=1 count=1 2>/dev/null)
            [ "$actual" = '!' ] || exit 3
            printf 'native-paste-once\r\n'
            IFS= read -r line
            """#)
    }

    private func expectPasteOutput(_ marker: String, in terminal: LocalProcessTerminalView)
        async throws
    {
        try await waitFor(marker) {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows).contains(marker)
        }
    }
}
