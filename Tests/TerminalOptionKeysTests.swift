import Carbon.HIToolbox

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func optionMetaMenuWorksWithAnInjectedTerminalSession() throws {
        let sessions = CompositionSessions()
        let app = try HostedCommandWindow(.emptyScript, makeSession: sessions.make).scoped()
        let session = try #require(sessions.created.first)
        let before = try app.command("Option as Meta for Text", in: "View")
        #expect(before.enabled && before.state == .on)
        try before.activate { !session.optionAsMetaKey }
        #expect(try app.command("Option as Meta for Text", in: "View").state == .off)
    }

    @Test
    func optionKeysKeepMetaLayoutTextAndWordEditing() async throws {
        let (_, controller, window) = try HostedCommandWindow(optionFixture).openWindow()
        let terminal = controller.terminal
        try await expectOutput("option-ready", in: terminal.transcript)
        try #require(window.firstResponder === terminal)
        #expect(terminal.optionAsMetaKey)

        try sendOptionKeys(to: window)
        try await expectOutput("bytes:", in: terminal.transcript)
        #expect(terminal.transcript.contains("bytes:1b62e288ab1b661b7f"))
    }

    @Test(arguments: [false, true])
    func optionMetaShortcutTogglesWithoutSendingInput(kitty: Bool) async throws {
        let (controller, window) = try AppFixture(optionShortcutFixture(kitty: kitty)).scoped()
            .firstWindow()
        let terminal = controller.terminal
        try await expectOutput("option-ready", in: terminal.transcript)
        try #require(window.firstResponder === terminal)
        let revision = terminal.session.inputRevision
        #expect(terminal.optionAsMetaKey)
        try sendOptionMetaShortcut(to: window)
        #expect(!terminal.optionAsMetaKey)
        try sendOptionMetaShortcut(to: window)
        #expect(terminal.optionAsMetaKey)
        #expect(terminal.session.inputRevision == revision)
        terminal.send(txt: "probe\n")
        try await expectOutput(":done", in: terminal.transcript)
        #expect(terminal.transcript.contains("shortcut-bytes:70726f6265:done"))
    }

    @Test
    func optionMetaMenuTogglesAndTracksOnlyTheFocusedPane() throws {
        let (app, controller, window) = try HostedCommandWindow(.waitingForInput).openWindow()
        let left = controller.terminal
        try app.split(.right)
        let right = controller.terminal
        let title = "Option as Meta for Text"
        let item = try app.item(title, in: "View")
        #expect(item.keyEquivalent == "o")
        #expect(item.keyEquivalentModifierMask == [.command, .option])
        let before = try app.command(title, in: "View")
        #expect(before.enabled && before.state == .on)
        try before.activate { !right.optionAsMetaKey && left.optionAsMetaKey }
        let after = try app.command(title, in: "View")
        #expect(after.enabled && after.state == .off)
        try #require(window.makeFirstResponder(left))
        let focused = try app.command(title, in: "View")
        #expect(focused.enabled && focused.state == .on)
        try app.prepared.verify(
            .init("o", keyCode: 31, modifiers: [.command, .option], characters: "ø"),
            in: app.root, item: item, target: app.delegate
        ) { !left.optionAsMetaKey && !right.optionAsMetaKey }
    }

    @Test(arguments: [false, true])
    func optionMetaRequiresUnobstructedTerminalFocus(sheet: Bool) async throws {
        let (app, terminal) = try AppFixture(.waitingForInput).openTerminal()
        let window = try #require(terminal.window)
        let item = try app.item("Option as Meta for Text", in: "View")
        let menu = try #require(item.menu)
        let modal = sheet ? try blockInput(in: window, message: "Modal test") : nil
        if !sheet { try app.press(.find, in: window) }
        try #require((window.firstResponder === terminal) == sheet)
        menu.update()
        #expect(!item.isEnabled && item.state == .off)
        try sendOptionMetaShortcut(to: modal ?? window)
        #expect(terminal.optionAsMetaKey)
        if let modal {
            window.endSheet(modal)
            try await eventually(window.attachedSheet, equals: nil)
        } else {
            try #require(window.makeFirstResponder(terminal))
        }
        menu.update()
        #expect(item.isEnabled && item.state == .on)
    }

    private func optionShortcutFixture(kitty: Bool) -> ShellLaunchPlan {
        let keyboardMode = kitty ? #"printf '\033[>31u'"# : ""
        return shellFixture(
            #"""
            /bin/stty raw -echo || exit 1
            \#(keyboardMode)
            printf 'option-ready\r\n'
            IFS= read -r input || exit 1
            bytes=$(printf '%s' "$input" | /usr/bin/od -An -v -tx1 | /usr/bin/tr -d '[:space:]')
            printf 'shortcut-bytes:%s:done\r\n' "$bytes"
            """#)
    }

    private func sendOptionMetaShortcut(to window: NSWindow) throws {
        // Give the installed menu first refusal, including the layout's composed character.
        let down = try optionMetaEvent(.keyDown, in: window)
        let menu = try #require(NSApp.mainMenu)
        if !menu.performKeyEquivalent(with: down) { window.sendEvent(down) }
        window.sendEvent(try optionMetaEvent(.keyUp, in: window))
    }

    private func optionMetaEvent(_ type: NSEvent.EventType, in window: NSWindow) throws -> NSEvent {
        try #require(
            NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: leftOption.union(.command),
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "ø",
                charactersIgnoringModifiers: "o", isARepeat: false, keyCode: UInt16(kVK_ANSI_O)))
    }

    private var leftOption: NSEvent.ModifierFlags {
        [.option, NSEvent.ModifierFlags(rawValue: UInt(NX_DEVICELALTKEYMASK))]
    }

    private func sendOptionKeys(to window: NSWindow) throws {
        let rightOption: NSEvent.ModifierFlags = [
            .option, NSEvent.ModifierFlags(rawValue: UInt(NX_DEVICERALTKEYMASK)),
        ]
        let arrow = String(try #require(UnicodeScalar(NSRightArrowFunctionKey)))
        try sendOptionKey(
            "∫", unmodified: "b", keyCode: kVK_ANSI_B, modifiers: leftOption, to: window)
        try sendOptionKey(
            "∫", unmodified: "b", keyCode: kVK_ANSI_B, modifiers: rightOption, to: window)
        try sendOptionKey(
            arrow, unmodified: arrow, keyCode: kVK_RightArrow, modifiers: rightOption, to: window)
        try sendOptionKey(
            "\u{7F}", unmodified: "\u{7F}", keyCode: kVK_Delete, modifiers: rightOption, to: window)
    }

    private func sendOptionKey(
        _ characters: String, unmodified: String, keyCode: Int, modifiers: NSEvent.ModifierFlags,
        to window: NSWindow
    ) throws {
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: unmodified, isARepeat: false,
                keyCode: UInt16(keyCode)))
        window.sendEvent(event)
    }
}

private let optionFixture = shellFixture(
    #"""
    /bin/stty raw -echo || exit 1
    printf 'option-ready\r\n'
    bytes=$(/usr/bin/od -An -v -N 9 -tx1 | /usr/bin/tr -d '[:space:]')
    printf 'bytes:%s\r\n' "$bytes"
    """#)
