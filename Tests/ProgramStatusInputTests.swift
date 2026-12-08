import AppKit
import Carbon.HIToolbox
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func forwardsEachF8PressAndReleaseWithoutAcknowledgingOnRelease() async throws {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        let app = AppFixture(functionKeyFixture, makeSession: { _ in session })
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let key = String(try #require(UnicodeScalar(NSF8FunctionKey)))
        let terminal = controller.terminal
        try await waitFor("key fixture") { keyOutput(terminal).contains("keys-ready") }
        try app.type(key, keyCode: UInt16(kVK_F8), in: terminal, modifiers: .function)
        terminal.feed(text: "\u{1B}]7501;state=done\u{7}")
        try await awaitIndicator("Result Ready", in: window)
        try app.type(
            key, keyCode: UInt16(kVK_F8), in: terminal, modifiers: .function, eventType: .keyUp)
        #expect(session.programStatuses.first?.hasReadyResult == true)
        try app.type(key, keyCode: UInt16(kVK_F8), in: terminal, modifiers: .function)
        try await waitFor("the press to clear the result badge") { window.tab.accessoryView == nil }
        try app.type("\r", keyCode: UInt16(kVK_Return), in: controller.terminal)
        try await waitFor("key report") { keyOutput(terminal).contains("keys=<") }
        #expect(keyOutput(terminal).contains("keys=<1b5b31397e1b5b31393b313a337e1b5b31397e>"))
    }

    private var functionKeyFixture: ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty -echo icanon icrnl || exit 1
            printf '\033[>3ukeys-ready\n'
            IFS= read -r keys || exit 1
            bytes=$(printf '%s' "$keys" | /usr/bin/od -An -v -tx1 | /usr/bin/tr -d '[:space:]')
            printf 'keys=<%s>\n' "$bytes"
            """#)
    }

    private func keyOutput(_ terminal: LocalProcessTerminalView) -> String {
        String(decoding: terminal.getBufferAsData(), as: UTF8.self)
    }
}
