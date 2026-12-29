import AppKit
import Carbon.HIToolbox
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func optionMetaMenuWorksWithAnInjectedTerminalSession() throws {
        let sessions = CompositionSessions()
        let app = try HostedCommandWindow(shellFixture(""), makeSession: sessions.make)
        defer { app.close() }
        let session = try #require(sessions.created.first)
        let before = try app.command("Option as Meta for Text", in: "View")
        #expect(before.enabled && before.state == .on)
        try before.activate { !session.optionAsMetaKey }
        #expect(try app.command("Option as Meta for Text", in: "View").state == .off)
    }

    @Test
    func optionKeysKeepMetaLayoutTextAndWordEditing() async throws {
        let app = try HostedCommandWindow(optionFixture)
        defer { app.close() }
        let controller = app.controller
        let window = app.window
        let terminal = controller.terminal
        try await waitFor("raw PTY input") { optionTranscript(terminal).contains("option-ready") }
        try #require(window.firstResponder === terminal)
        #expect(terminal.optionAsMetaKey)
        #expect(terminal.optionAsMetaSide == .left)
        #expect(terminal.optionAsMetaKeyForFunctionalKeys)

        try sendOptionKeys(to: window)
        try await waitFor("child received Option key bytes") {
            optionTranscript(terminal).contains("bytes:")
        }
        #expect(optionTranscript(terminal).contains("bytes:1b62e288ab1b661b7f"))
    }

    @Test(arguments: [false, true])
    func optionMetaShortcutTogglesWithoutSendingInput(kitty: Bool) async throws {
        let app = AppFixture(optionShortcutFixture(kitty: kitty))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let terminal = controller.terminal
        try await waitFor("raw PTY input") { optionTranscript(terminal).contains("option-ready") }
        try #require(window.firstResponder === terminal)
        #expect(terminal.keyboardModes.kittyFlags.rawValue == (kitty ? 31 : 0))
        #expect(terminal.optionAsMetaKey)
        try sendOptionMetaShortcut(to: window)
        #expect(!terminal.optionAsMetaKey)
        try sendOptionMetaShortcut(to: window)
        #expect(terminal.optionAsMetaKey)
        terminal.send(txt: "probe\n")
        try await waitFor("child received the input probe") {
            optionTranscript(terminal).contains(":done")
        }
        #expect(optionTranscript(terminal).contains("shortcut-bytes:70726f6265:done"))
    }

    @Test
    func optionMetaMenuTogglesAndTracksOnlyTheFocusedPane() throws {
        let app = try HostedCommandWindow(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let controller = app.controller
        let window = app.window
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

    @Test
    func optionMetaMenuRequiresTerminalKeyboardFocus() throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        let window = try #require(terminal.window)
        let item = try optionMetaMenuItem(in: app)
        let menu = try #require(item.menu)
        try app.press("f", keyCode: UInt16(kVK_ANSI_F), in: window)
        try #require(window.firstResponder !== terminal)
        menu.update()
        #expect(!item.isEnabled && item.state == .off)
        try sendOptionMetaShortcut(to: window)
        #expect(terminal.optionAsMetaKey)
        try #require(window.makeFirstResponder(terminal))
        menu.update()
        #expect(item.isEnabled && item.state == .on)
    }

    @Test
    func optionMetaMenuDisablesWhileASheetBlocksThePane() async throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        let window = try #require(terminal.window)
        let item = try optionMetaMenuItem(in: app)
        let menu = try #require(item.menu)
        let alert = NSAlert()
        alert.messageText = "Modal test"
        alert.beginSheetModal(for: window, completionHandler: nil)
        let sheet = try #require(window.attachedSheet)
        defer { if window.attachedSheet === sheet { window.endSheet(sheet) } }

        try #require(window.firstResponder === terminal)
        menu.update()
        #expect(!item.isEnabled && item.state == .off)
        try sendOptionMetaShortcut(to: sheet)
        #expect(terminal.optionAsMetaKey)

        window.endSheet(sheet)
        try await waitFor("the sheet to close") { window.attachedSheet == nil }
        menu.update()
        #expect(item.isEnabled && item.state == .on)
    }

    private func optionMetaMenuItem(in app: AppFixture) throws -> NSMenuItem {
        let view = app.application.mainMenu?.item(withTitle: "View")?.submenu
        return try #require(view?.item(withTitle: "Option as Meta for Text"))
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
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            window.sendEvent(try optionMetaEvent(type, in: window))
        }
    }

    private func optionMetaEvent(_ type: NSEvent.EventType, in window: NSWindow) throws -> NSEvent {
        try #require(
            NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: leftOption.union(.command),
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "ø",
                charactersIgnoringModifiers: "o", isARepeat: false, keyCode: UInt16(kVK_ANSI_O)))
    }

    private var optionFixture: ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty raw -echo || exit 1
            printf 'option-ready\r\n'
            bytes=$(/usr/bin/od -An -v -N 9 -tx1 | /usr/bin/tr -d '[:space:]')
            printf 'bytes:%s\r\n' "$bytes"
            """#)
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

    private func optionTranscript(_ terminal: LocalProcessTerminalView) -> String {
        String(decoding: terminal.getBufferAsData(), as: UTF8.self)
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
