// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    enum ClipboardConsent: CaseIterable {
        case paste, read

        var message: String {
            self == .paste ? "Paste this text?" : "Let this session read the clipboard?"
        }

        var action: String { self == .paste ? "Paste" : "Allow Once" }
    }

    @Test(arguments: ClipboardConsent.allCases)
    func clipboardConsentCanBeDeclinedWithTheAccessibleDefault(request: ClipboardConsent)
        async throws
    {
        let board = privatePasteboard()
        try #require(board.setString("dummy\n", forType: .string))
        let changeCount = board.changeCount
        let (app, pane) = try AppFixture.clipboard(consentPrompt, board: board).openTerminal()
        let window = try #require(pane.window)
        try #require(pane.clipboard === board)
        try await eventually(pane.visibleRowsText(0..<1), equals: ["ready"])
        if request == .paste {
            try app.pasteThroughMenu(in: window)
        } else {
            pane.send(txt: "query\n")
        }
        try await answerClipboardPrompt(request, allow: false, in: window)
        #expect(window.accessibilityFocusedUIElement as? NSView === pane)
        try await verifyInputAfterCancellation(in: pane, app: app)
        #expect(board.changeCount == changeCount && board.string(forType: .string) == "dummy\n")
    }

    private func verifyInputAfterCancellation(in pane: PrismTerminalView, app: AppFixture)
        async throws
    {
        try app.type(.x, .enter, in: pane)
        try await waitFor("the child to check its input") {
            let result = pane.visibleRowsText(1..<2).first
            return result == "only x" || result == "unexpected input"
        }
        #expect(pane.visibleRowsText(1..<2) == ["only x"])
    }

    // Compare in the child. Echoing an unexpected OSC 52 reply would let
    // the emulator consume it as a clipboard write and hide it from the test.

    func answerClipboardPrompt(_ request: ClipboardConsent, allow: Bool, in window: NSWindow)
        async throws
    {
        try await waitFor("the consent sheet") { window.attachedSheet?.isVisible == true }
        let sheet = try #require(window.attachedSheet)
        defer { if window.attachedSheet === sheet { window.endSheet(sheet) } }
        let content = try #require(sheet.contentView)
        let text = staticTextValues(in: sheet)
        #expect(text.contains(request.message))
        if !allow { #expect(!text.contains { $0.contains("dummy") }) }
        let action = try accessibleAlertButton(request.action, in: content)
        let cancel = try accessibleAlertButton("Cancel", in: content)
        #expect(action.keyEquivalent.isEmpty)
        try #require(sheet.defaultButtonCell?.controlView === cancel)
        let response = allow ? action : cancel
        response.performClick(nil)
        try await waitFor("the consent sheet to close") { window.attachedSheet == nil }
        await drainTerminalCallbacks()
    }

    @Test(arguments: [true, false])
    func escapeCancelsOnlyTheAddressedClipboardPrompt(newestFirst: Bool) async throws {
        let app = AppFixture.clipboard(shellFixture("printf 'ready\\n'; IFS= read -r reply"))
            .scoped()
        app.delegate.newWindow(nil)
        let controllers = app.delegate.controllers
        try #require(controllers.count == 2)
        let first = try await showPastePrompt(in: controllers[0])
        let second = try await showPastePrompt(in: controllers[1])
        let (target, other) = newestFirst ? (second, first) : (first, second)
        try app.sendEscape(to: target.sheet)
        try await waitFor("the selected prompt to close") { target.window.attachedSheet == nil }
        try #require(other.window.attachedSheet === other.sheet)
        try app.sendEscape(to: other.sheet)
        try await waitFor("the remaining prompt to close") { other.window.attachedSheet == nil }
    }

    private func showPastePrompt(in controller: TerminalWindowController) async throws
        -> (window: NSWindow, sheet: NSWindow)
    {
        let window = try #require(controller.window)
        try await eventually(controller.terminal.visibleRowsText(0..<1), equals: ["ready"])
        controller.terminal.session.paste("discard\n")
        return (window, try #require(window.attachedSheet))
    }
}

extension TerminalWindowTests {
    @Test
    func clipboardWritesFollowTheFocusedSplitPane() async throws {
        let pasteboard = privatePasteboard()
        let app = AppFixture.clipboard(clipboardWriteFixture(), board: pasteboard).scoped()
        let controller = try #require(app.delegate.controllers.first)
        let left = controller.terminal
        let right = try app.splitRight(in: controller)

        try await right.requestClipboardWrite("right")
        #expect(pasteboard.string(forType: .string) == "right")
        try await left.requestClipboardWrite("left-away")
        #expect(pasteboard.string(forType: .string) == "right")

        controller.focusOtherPane()
        try #require(controller.terminal === left)
        try await left.requestClipboardWrite("left")
        #expect(pasteboard.string(forType: .string) == "left")
        try await right.requestClipboardWrite("right-away")
        #expect(pasteboard.string(forType: .string) == "left")
    }

    @Test
    func nonKeyWindowRejectsProgrammaticWritesWithoutDisablingCopy() async throws {
        let pasteboard = privatePasteboard()
        try #require(pasteboard.setString("original", forType: .string))
        let app = AppFixture.clipboard(clipboardWriteFixture(), board: pasteboard, isTarget: false)
            .scoped()
        let (controller, window) = try app.firstWindow()
        let terminal = controller.terminal
        try #require(window.firstResponder === terminal)

        try await terminal.requestClipboardWrite("nonkey")
        #expect(pasteboard.string(forType: .string) == "original")

        window.makeKeyAndOrderFront(nil)
        terminal.select(0..<"write-ready".count)
        try #require(terminal.selectedPlainText == "write-ready")
        try app.copyThroughMenu(in: window)
        #expect(pasteboard.string(forType: .string) == "write-ready")
    }

    @Test
    func closingSessionRevokesQueuedClipboardWritesWhileChildIsStillRunning() async throws {
        let gate = DispatchGroup()
        let process = TerminalProcess { gate.notify(queue: .global(), execute: $0) }
        let plan = clipboardWriteFixture(ignoresTermination: true)
        let app = try HostedCommandWindow(
            plan,
            makeSession: { frame in
                let session = PrismSession(frame: frame, process: process)
                session.clipboard = PrismClipboard(session: session, isTargetWindow: { _ in true })
                return session
            }
        ).scoped()

        // Hold escalation until the queued delivery has had a chance to run.
        gate.enter()
        do {
            defer { gate.leave() }
            try await verifyRevokedWrite(in: app)
        }
        try await eventually(!process.running)
    }

    private func verifyRevokedWrite(in app: HostedCommandWindow) async throws {
        let controller = app.controller
        let terminal = controller.terminal
        let pasteboard = terminal.clipboard
        try await terminal.requestClipboardWrite("original")
        try #require(pasteboard.string(forType: .string) == "original")
        let shell = terminal.process.shellPid
        try terminal.queueClipboardWrite("stale")

        controller.closeSession()
        try #require(terminal.process.running && shell > 0 && terminal.process.shellPid == shell)
        try #require(app.window.firstResponder === terminal && controller.terminal === terminal)
        await drainTerminalCallbacks()
        #expect(pasteboard.string(forType: .string) == "original")

        #expect(terminal.process.shellPid == shell)
        #expect(!terminal.session.send([13]))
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
}

private let consentPrompt = shellFixture(
    #"""
    /bin/stty -echo || exit 1
    printf 'ready\n'
    IFS= read -r reply || exit 1
    if [ "$reply" = query ]; then
        printf '\033]52;p;?\033\\'
        IFS= read -r reply || exit 1
    fi
    if [ "$reply" = x ]; then printf 'only x\n'; else printf 'unexpected input\n'; fi
    IFS= read -r finish
    """#)

extension AppFixture {
    func copyThroughMenu(in window: NSWindow) throws {
        let copy = try item("Copy", in: "Edit")
        #expect(copy.keyEquivalent == "c" && copy.keyEquivalentModifierMask == .command)
        let action = try #require(copy.action)
        let responder = try #require(window.firstResponder)
        // Route to the pane's responder even if the test host is in the background.
        try #require(application.sendAction(action, to: responder, from: copy))
    }
}

extension PrismTerminalView {
    fileprivate func requestClipboardWrite(_ text: String) async throws {
        try await expectOutput("write-ready", in: transcript)
        let marker = sendClipboardWrite(text)
        try await expectOutput(marker, in: transcript)
        // The parser enqueues the OSC 52 callback before publishing the marker.
        await drainTerminalCallbacks()
    }

    fileprivate func sendClipboardWrite(_ text: String) -> String {
        let payload = Data(text.utf8).base64EncodedString()
        send(txt: "\(payload)\n")
        return "write-sent:\(payload)\n"
    }

    fileprivate func queueClipboardWrite(_ text: String) throws {
        let marker = sendClipboardWrite(text)
        try whileHoldingMainActor("the child's write to queue before close") {
            parsedText.contains(marker)
        }
    }
}
