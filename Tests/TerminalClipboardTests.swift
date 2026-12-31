import AppKitTesting
import Synchronization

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
    func clipboardReadUsesTheForegroundSnapshotFromPreparation() async throws {
        let board = privatePasteboard()
        let app = try HostedCommandWindow(.prompt("'ready'")).scoped()
        let terminal = app.controller.terminal
        let session = terminal.session
        terminal.clipboard = board
        try await terminal.expectVisibleLine("ready")
        let job = try #require(session.process.foregroundJob())
        let origin = PrismOutput.Origin(job)
        session.clipboard = PrismClipboard(session: session, isTargetWindow: { _ in true })
        session.targets = TerminalInputTargets {
            TerminalForegroundJob(shellPID: getpid(), shellGroup: getpgrp(), group: getpgrp())
        }
        let count = board.changeCount
        session.clipboard.receive("p;?", origin: origin) { _ in Issue.record("Unexpected reply") }
        #expect(board.changeCount == count)
        #expect(app.window.attachedSheet == nil)
        try app.prepared.host.checkIsolation()
    }

    @Test
    func unsafePasteCanBeCancelledOrApproved() async throws {
        let (app, controller, window) = try AppFixture.clipboard(pasteFixture).openWindow()
        window.makeKeyAndOrderFront(nil)
        try await controller.waitForOutput("paste-ready")
        controller.terminal.feed(text: "\u{1B}]7501;state=done\u{7}")

        try await cancelUnsafePastes(in: controller, window: window, app: app)
        try await window.awaitIndicator("Result Ready")
        controller.terminal.session.paste("safe")
        try await waitFor("the sent paste to clear the result") { window.tab.accessoryView == nil }
        controller.terminal.send(txt: "\r")
        try await controller.waitForOutput("[received:safe]")
        #expect(!controller.terminal.transcript.contains("[received:discarded]"))

        controller.terminal.session.paste("approved\n")
        let sheet = try #require(window.attachedSheet)
        window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
        try await controller.waitForOutput("[received:approved]")
    }

    @Test
    func exitingShellDismissesItsPendingPasteConfirmation() async throws {
        let shell = shellFixture("printf 'paste-ready\\n'; IFS= read -r finish")
        let (controller, window) = try AppFixture.clipboard(shell).scoped().firstWindow()
        try await controller.waitForOutput("paste-ready")
        controller.terminal.session.paste("pending\n")
        try #require(window.attachedSheet != nil)

        controller.terminal.send(txt: "\n")
        try await waitFor("the exited shell's paste dialog to close") {
            window.title == "Moon Rabbit — Shell exited" && window.attachedSheet == nil
        }
    }

    @Test
    func pasteApprovalDoesNotSurviveATerminalModeChange() async throws {
        let (controller, window) = try AppFixture.clipboard(pasteFixture).scoped().firstWindow()
        try await controller.waitForOutput("paste-ready")
        controller.terminal.session.paste("stale-approval\n")
        let sheet = try #require(window.attachedSheet)
        controller.terminal.feed(text: "\u{1b}[?2004h")
        try await waitFor("bracketed paste") {
            controller.terminal.session.bracketedPaste
        }
        window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
        controller.terminal.send(txt: "continued\r")
        try await controller.waitForOutput("[received:continued]")
        #expect(!controller.terminal.transcript.contains("stale-approval"))
    }

    private func cancelUnsafePastes(
        in controller: TerminalWindowController, window: NSWindow, app: AppFixture
    ) async throws {
        for text in ["discarded\n", "discarded\r", "discarded\r\n"] {
            controller.terminal.session.paste(text)
            let sheet = try #require(window.attachedSheet)
            try app.sendEscape(to: sheet)
            try await waitFor("paste dialog closes") { window.attachedSheet == nil }
        }
    }

    @Test(arguments: [true, false])
    func clipboardReadRequiresConsentForTheSameContents(unchanged: Bool) async throws {
        let pasteboard = privatePasteboard()
        pasteboard.setString("secret", forType: .string)
        let app = AppFixture.clipboard(clipboardReadFixture, board: pasteboard).scoped()
        let (controller, window) = try app.firstWindow()
        window.makeKeyAndOrderFront(nil)
        try await controller.waitForOutput("read-ready")
        try await controller.terminal.sendLine("query", until: window.attachedSheet != nil)
        try await window.awaitIndicator("Result Ready")
        if !unchanged {
            pasteboard.clearContents()
            pasteboard.setString("other!", forType: .string)
        }
        try await answerClipboardPrompt(.read, allow: true, in: window)
        if !unchanged { controller.terminal.send(txt: String(repeating: "x", count: 17)) }
        try await controller.waitForOutput(unchanged ? "read-approved" : "read-blocked")
        try await window.awaitIndicator(unchanged ? "Result Ready" : nil)
    }

    @Test
    func clipboardReadIsAvailableOnlyToTheFocusedPane() async throws {
        let pasteboard = privatePasteboard()
        pasteboard.setString("secret", forType: .string)
        let app = AppFixture.clipboard(clipboardReadFixture, board: pasteboard).scoped()
        let (controller, window) = try app.firstWindow()
        let original = controller.terminal
        let split = try app.splitRight(in: controller)
        try await eventually([original, split].allSatisfy { $0.transcript.contains("read-ready") })
        original.send(txt: "query\n")
        try await expectOutput("read-query-sent", in: original.transcript)
        original.send(txt: String(repeating: "x", count: 17))
        try await expectOutput("read-blocked", in: original.transcript)
        #expect(window.attachedSheet == nil)

        try await controller.approveFocusedClipboardRead(window: window)
    }
}

private let clipboardReadFixture = shellFixture(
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

private let pasteFixture = shellFixture(
    #"""
    printf 'paste-ready\n'
    while IFS= read -r line; do printf '[received:%s]\n' "$line"; done
    """#)

extension TerminalWindowController {
    fileprivate func approveFocusedClipboardRead(window: NSWindow) async throws {
        try await terminal.sendLine("query", until: window.attachedSheet != nil)
        let sheet = try #require(window.attachedSheet)
        window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
        try await waitForOutput("read-approved")
    }

    fileprivate func waitForOutput(_ text: String) async throws {
        try await expectOutput(text, in: terminal.transcript)
    }
}
