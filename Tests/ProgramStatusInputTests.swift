import Carbon.HIToolbox

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func forwardsEachF8PressAndReleaseWithoutAcknowledgingOnRelease() async throws {
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        let (app, controller, window) = try AppFixture(
            functionKeyFixture, makeSession: { _ in session }
        ).openWindow()
        let key = String(try #require(UnicodeScalar(NSF8FunctionKey)))
        let terminal = controller.terminal
        try await expectOutput("keys-ready", in: terminal.transcript)
        try app.type(key, keyCode: UInt16(kVK_F8), in: terminal, modifiers: .function)
        terminal.feed(text: "\u{1B}]7501;state=done\u{7}")
        try await window.awaitIndicator("Result Ready")
        let beforeRelease = session.inputRevision
        try app.type(
            key, keyCode: UInt16(kVK_F8), in: terminal, modifiers: .function, eventType: .keyUp)
        #expect(session.inputRevision == beforeRelease)
        #expect(session.programStatuses.first?.hasReadyResult == true)
        try app.type(key, keyCode: UInt16(kVK_F8), in: terminal, modifiers: .function)
        try await waitFor("the press to clear the result badge") { window.tab.accessoryView == nil }
        try app.type(.enter, in: controller.terminal)
        try await expectOutput("keys=<", in: terminal.transcript)
        #expect(terminal.transcript.contains("keys=<1b5b31397e1b5b31397e>"))
    }
}

private let functionKeyFixture = shellFixture(
    #"""
    /bin/stty -echo icanon icrnl || exit 1
    printf '\033[>3ukeys-ready\n'
    IFS= read -r keys || exit 1
    bytes=$(printf '%s' "$keys" | /usr/bin/od -An -v -tx1 | /usr/bin/tr -d '[:space:]')
    printf 'keys=<%s>\n' "$bytes"
    """#)
