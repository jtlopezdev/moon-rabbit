import AppKit
import SwiftTerm
import Synchronization
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func delayedInputSharesAWatchOnlyWhilePending() throws {
        let targets = TerminalInputTargets {
            TerminalForegroundJob(shellPID: getpid(), shellGroup: getpgrp(), group: getpgrp())
        }
        weak var watched: TerminalInputTarget?
        do {
            let original = try #require(targets.snapshot())
            #expect(targets.snapshot() === original)
            targets.invalidate()
            targets.invalidate()
            let next = try #require(targets.snapshot())
            #expect(next !== original)
            watched = next
        }
        #expect(watched == nil)
    }

    @Test
    func delayedInputRequiresAnObservableGroupLeader() {
        let targets = TerminalInputTargets {
            TerminalForegroundJob(shellPID: getpid(), shellGroup: getpgrp(), group: .max)
        }
        #expect(targets.snapshot() == nil)
    }

    @Test
    func clipboardReadUsesTheForegroundSnapshotFromPreparation() throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let terminal = SystemAppearanceTerminalView(frame: .zero)
        let window = NSWindow(
            contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = terminal
        let original = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: getpid())
        let foreground = Mutex(original)
        let clipboard = TerminalClipboard(
            terminal: terminal, pasteboard: pasteboard, isTargetWindow: { _ in true },
            inputTargets: TerminalInputTargets { foreground.withLock { $0 } })
        defer {
            clipboard.deactivate()
            window.orderOut(nil)
            _ = terminal.updateUiClosed()
        }

        let prepare = try #require(terminal.clipboardReadRequestHandler)
        let deliver = try #require(prepare("p"))
        foreground.withLock { $0 = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 12) }
        var denied = false
        deliver { denied = $0 == nil }
        #expect(denied)
        #expect(window.attachedSheet == nil)
    }

    @Test
    func unsafePasteCanBeCancelledOrApproved() async throws {
        let app = AppFixture(pasteFixture) { frame in
            SwiftTermSession(frame: frame, isClipboardTarget: { _ in true })
        }
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        window.makeKeyAndOrderFront(nil)
        try await waitForOutput("paste-ready", in: controller)
        controller.terminal.feed(text: "\u{1B}]7501;state=done\u{7}")

        try await cancelUnsafePastes(in: controller, window: window)
        try await awaitIndicator("Result Ready", in: window)
        controller.terminal.pasteText("safe")
        try await waitFor("the sent paste to clear the result") { window.tab.accessoryView == nil }
        controller.terminal.send(txt: "\r")
        try await waitForOutput("[received:safe]", in: controller)
        #expect(!clipboardOutput(controller.terminal).contains("[received:discarded]"))

        controller.terminal.pasteText("approved\n")
        let sheet = try #require(window.attachedSheet)
        window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
        try await waitForOutput("[received:approved]", in: controller)
    }

    @Test
    func exitingShellDismissesItsPendingPasteConfirmation() async throws {
        let shell = shellFixture("printf 'paste-ready\\n'; IFS= read -r finish")
        let app = AppFixture(shell) { frame in
            SwiftTermSession(frame: frame, isClipboardTarget: { _ in true })
        }
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        try await waitForOutput("paste-ready", in: controller)
        controller.terminal.pasteText("pending\n")
        try #require(window.attachedSheet != nil)

        controller.terminal.send(txt: "\n")
        try await waitFor("the exited shell's paste dialog to close") {
            window.title == "Moon Rabbit — Shell exited" && window.attachedSheet == nil
        }
    }

    @Test
    func pasteApprovalDoesNotSurviveATerminalModeChange() async throws {
        let app = AppFixture(pasteFixture) { frame in
            SwiftTermSession(frame: frame, isClipboardTarget: { _ in true })
        }
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        try await waitForOutput("paste-ready", in: controller)
        controller.terminal.pasteText("stale-approval\n")
        let sheet = try #require(window.attachedSheet)
        controller.terminal.feed(text: "\u{1b}[?2004h")
        try await waitFor("bracketed paste") {
            controller.terminal.terminalInputStateSnapshot()?.bracketedPasteMode == true
        }
        window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
        controller.terminal.send(txt: "continued\r")
        try await waitForOutput("[received:continued]", in: controller)
        #expect(!clipboardOutput(controller.terminal).contains("stale-approval"))
    }

    private func cancelUnsafePastes(in controller: TerminalWindowController, window: NSWindow)
        async throws
    {
        for text in ["discarded\n", "discarded\r", "discarded\r\n"] {
            controller.terminal.pasteText(text)
            let sheet = try #require(window.attachedSheet)
            window.endSheet(sheet, returnCode: .alertSecondButtonReturn)
            try await waitFor("paste dialog closes") { window.attachedSheet == nil }
        }
    }

    @Test(arguments: [true, false])
    func clipboardReadRequiresConsentForTheSameContents(unchanged: Bool) async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.setString("secret", forType: .string)
        let app = AppFixture(clipboardReadFixture) { frame in
            SwiftTermSession(
                frame: frame, clipboardPasteboard: pasteboard, isClipboardTarget: { _ in true })
        }
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        window.makeKeyAndOrderFront(nil)
        try await waitForOutput("read-ready", in: controller)
        controller.terminal.send(txt: "query\n")
        try await waitFor("clipboard read dialog") { window.attachedSheet != nil }
        try await awaitIndicator("Result Ready", in: window)
        let sheet = try #require(window.attachedSheet)
        if !unchanged {
            pasteboard.clearContents()
            pasteboard.setString("other!", forType: .string)
        }
        window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
        if !unchanged { controller.terminal.send(txt: String(repeating: "x", count: 17)) }
        try await waitForOutput(unchanged ? "read-approved" : "read-blocked", in: controller)
        try await awaitIndicator(unchanged ? "Result Ready" : nil, in: window)
    }

    @Test
    func clipboardReadIsAvailableOnlyToTheFocusedPane() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.setString("secret", forType: .string)
        let app = AppFixture(clipboardReadFixture) { frame in
            SwiftTermSession(
                frame: frame, clipboardPasteboard: pasteboard, isClipboardTarget: { _ in true })
        }
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let original = controller.terminal
        let split = try app.splitRight(in: controller)
        try await waitFor("both clipboard fixtures") {
            [original, split].allSatisfy { clipboardOutput($0).contains("read-ready") }
        }
        original.send(txt: "query\n")
        try await waitFor("background pane sent its clipboard query") {
            clipboardOutput(original).contains("read-query-sent")
        }
        original.send(txt: String(repeating: "x", count: 17))
        try await waitFor("background clipboard read denied") {
            clipboardOutput(original).contains("read-blocked")
        }
        #expect(window.attachedSheet == nil)

        try await approveFocusedClipboardRead(in: controller, window: window)
    }

    private func approveFocusedClipboardRead(
        in controller: TerminalWindowController, window: NSWindow
    ) async throws {
        controller.terminal.send(txt: "query\n")
        try await waitFor("focused clipboard read dialog") { window.attachedSheet != nil }
        let sheet = try #require(window.attachedSheet)
        window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
        try await waitForOutput("read-approved", in: controller)
    }

    private var clipboardReadFixture: ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty -echo
            printf 'read-ready\n'
            IFS= read -r line || exit 1
            /bin/stty -icanon min 1 time 0
            expected=$(printf '\033]52;p;c2VjcmV0\033\\')
            printf '\033]52;p;?\033\\'
            printf '\033]7501;state=done\007'
            printf 'read-query-sent\n'
            actual=$(/bin/dd bs=1 count="${#expected}" 2>/dev/null)
            if [ "$actual" = "$expected" ]; then printf 'read-approved\n'
            elif [ "$actual" = xxxxxxxxxxxxxxxxx ]; then printf 'read-blocked\n'
            else printf 'read-unexpected\n'; fi
            /bin/stty icanon
            IFS= read -r line
            """#)
    }

    private var pasteFixture: ShellLaunchPlan {
        shellFixture(
            #"""
            printf 'paste-ready\n'
            while IFS= read -r line; do printf '[received:%s]\n' "$line"; done
            """#)
    }

    private func waitForOutput(_ text: String, in controller: TerminalWindowController) async throws
    {
        try await waitFor(text) { clipboardOutput(controller.terminal).contains(text) }
    }

    private func clipboardOutput(_ terminal: LocalProcessTerminalView) -> String {
        String(decoding: terminal.getBufferAsData(), as: UTF8.self)
    }
}
