@testable import MoonRabbit

extension TerminalWindowTests {
    enum PasteMode: CaseIterable {
        case ordinary, bracketed, hostApproval
    }

    @Test(arguments: PasteMode.allCases)
    func nativePasteRequiresOneApprovalWhenNeeded(mode: PasteMode) async throws {
        let board = privatePasteboard()
        try #require(board.setString("alpha\rbeta", forType: .string))
        let plan = nativePasteFixture(bracketed: mode == .bracketed)
        let fixture =
            mode == .hostApproval ? AppFixture(plan, board: board) : .clipboard(plan, board: board)
        let (app, controller, window) = try fixture.openWindow()
        let terminal = controller.terminal
        if mode != .hostApproval { window.makeKeyAndOrderFront(nil) }
        try await terminal.expectVisibleLine("native-paste-ready")
        try #require(
            terminal.session.bracketedPaste == (mode == .bracketed))
        var requests = 0
        if mode == .hostApproval { approveTwice(in: terminal) { requests += 1 } }
        try app.pasteThroughMenu(in: window)
        if mode == .ordinary { try await answerClipboardPrompt(.paste, allow: true, in: window) }
        #expect(requests == (mode == .hostApproval ? 1 : 0))
        #expect(window.attachedSheet == nil)
        try await terminal.expectVisibleLine("native-paste-matched")
        terminal.send(txt: "!")
        try await terminal.expectVisibleLine("native-paste-once")
    }

    private func approveTwice(in terminal: PrismTerminalView, onRequest: @escaping () -> Void) {
        terminal.session.clipboard = PrismClipboard(
            session: terminal.session,
            present: { alert, _, _, reply in
                #expect(alert.messageText == "Paste this text?")
                onRequest()
                reply(.alertFirstButtonReturn)
                reply(.alertFirstButtonReturn)
            }, isTargetWindow: { _ in true })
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

    enum InputRoute {
        case pasteTwice, bracketedTwice, drop, approve
    }

    @Test(arguments: [
        (InputRoute.pasteTwice, "one", "oneone\r\r", 4),
        (
            .bracketedTwice, "one\ntwo",
            "\u{1b}[200~one\ntwo\u{1b}[201~\u{1b}[200~one\ntwo\u{1b}[201~\r\r", 4
        ),
        (.drop, "/bin/ls", "'/bin/ls'\r", 2),
        (.approve, "one\rtwo", "one\rtwo\r", 2),
    ])
    func nativeInputPrecedesImmediateReturn(
        route: InputRoute, input: String, expected: String, sends: Int
    ) async throws {
        let board = privatePasteboard()
        if route == .drop {
            try #require(board.writeObjects([URL(fileURLWithPath: input) as NSURL]))
        } else {
            try #require(board.setString(input, forType: .string))
        }
        let bracketed = route == .bracketedTwice
        let (app, pane, bytes) = try await inputReader(bracketed: bracketed) { plan in
            switch route {
            case .drop: AppFixture(plan)
            case .approve: .clipboard(plan, board: board)
            case .pasteTwice, .bracketedTwice: AppFixture(plan, board: board)
            }
        }
        try #require(pane.session.bracketedPaste == bracketed)
        let before = pane.session.inputRevision
        try app.insertAndReturn(route, in: pane, board: board)
        if route != .approve { #expect(pane.session.inputRevision == before + UInt64(sends)) }
        try await verifyPastedBytes(Data(expected.utf8), at: bytes)
        #expect(pane.session.inputRevision == before + UInt64(sends))
    }
}

extension AppFixture {
    func pasteThroughMenu(in window: NSWindow) throws {
        let paste = try item("Paste", in: "Edit")
        #expect(paste.keyEquivalent == "v" && paste.keyEquivalentModifierMask == .command)
        let action = try #require(paste.action)
        let responder = try #require(window.firstResponder)
        let controller = try #require(window.windowController as? TerminalWindowController)
        try #require(responder === controller.terminalView)
        // Use the pane's responder when the test host is in the background.
        try #require(application.sendAction(action, to: responder, from: paste))
    }

    fileprivate func insertAndReturn(
        _ route: TerminalWindowTests.InputRoute, in pane: PrismTerminalView,
        board: NSPasteboard
    ) throws {
        let window = try #require(pane.window)
        switch route {
        case .drop:
            try #require(pane.performDragOperation(FileDropDraggingInfo(board)))
            try type(.enter, in: pane)
        case .approve:
            let before = pane.session.inputRevision
            try sendReturnOnApproval(in: pane)
            try pasteThroughMenu(in: window)
            let content = try #require(window.attachedSheet?.contentView)
            let button = try #require(alertButton("Paste", in: content))
            #expect(pane.session.inputRevision == before)
            button.performClick(nil)
        case .pasteTwice, .bracketedTwice:
            try pasteThroughMenu(in: window)
            try pasteThroughMenu(in: window)
            try type(.enter, .enter, in: pane)
        }
    }

    fileprivate func sendReturnOnApproval(in terminal: PrismTerminalView) throws {
        let window = try #require(terminal.window)
        let event = try keyEvent("\r", keyCode: 36, in: window, modifiers: [])
        terminal.session.clipboard = PrismClipboard(
            session: terminal.session,
            present: { alert, owner, escape, reply in
                presentTerminalAlert(alert, in: owner, escapeResponse: escape) {
                    [weak owner] response in
                    #expect(response == .alertFirstButtonReturn)
                    reply(response)
                    // A later turn could let a queued paste overtake this key.
                    owner?.sendEvent(event)
                }
            }, isTargetWindow: { _ in true })
    }
}
