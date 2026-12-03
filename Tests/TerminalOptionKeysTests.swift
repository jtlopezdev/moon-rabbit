import AppKit
import Carbon.HIToolbox
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func optionKeysKeepMetaLayoutTextAndWordEditing() async throws {
        let app = AppFixture(optionFixture)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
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

    @Test
    func optionMetaShortcutTogglesTheFocusedSession() throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let terminal = controller.terminal
        let modifiers = leftOption.union(.command)
        try #require(window.firstResponder === terminal)
        #expect(terminal.optionAsMetaKey)
        try sendOptionKey(
            "ø", unmodified: "o", keyCode: kVK_ANSI_O, modifiers: modifiers, to: window)
        #expect(!terminal.optionAsMetaKey)
        try sendOptionKey(
            "ø", unmodified: "o", keyCode: kVK_ANSI_O, modifiers: modifiers, to: window)
        #expect(terminal.optionAsMetaKey)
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
