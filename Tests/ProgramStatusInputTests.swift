import AppKit
import Carbon.HIToolbox
import SwiftTerm
import Testing

@testable import MoonRabbit

struct ProgramStatusInputTests {
    @Test(arguments: ["click_events=1", "cl=line"])
    func semanticPromptClickAcknowledgesOnlyIfItSendsInput(mode: String) throws {
        let recorder = InputRecorder()
        let terminal = Terminal(delegate: recorder, options: TerminalOptions(cols: 20, rows: 4))
        terminal.feed(
            text: "\u{1B}]7501;state=done\u{7}\u{1B}]133;A;\(mode)\u{7}>\u{1B}]133;B\u{7}hi")
        #expect(!terminal.handleSemanticPromptClick(at: Position(col: 1, row: 1)))
        #expect(recorder.bytes.isEmpty)
        #expect(terminal.programStatus()?.isAcknowledged == false)

        try #require(terminal.handleSemanticPromptClick(at: Position(col: 1, row: 0)))
        let expected = mode == "click_events=1" ? "\u{1B}[<0;2;1M" : "\u{1B}[D\u{1B}[D"
        #expect(String(decoding: recorder.bytes, as: UTF8.self) == expected)
        #expect(terminal.programStatus()?.isAcknowledged == true)
    }

    @Test
    func automaticFocusReportsLeaveTheResultUnacknowledged() {
        let recorder = InputRecorder()
        let terminal = Terminal(delegate: recorder)
        terminal.feed(text: "\u{1B}]7501;state=done\u{7}\u{1B}[?1004h")
        terminal.setTerminalFocus(false)
        terminal.setTerminalFocus(true)

        #expect(String(decoding: recorder.bytes.suffix(6), as: UTF8.self) == "\u{1B}[O\u{1B}[I")
        #expect(terminal.programStatus()?.isAcknowledged == false)
    }
}

private final class InputRecorder: TerminalDelegate {
    private(set) var bytes: [UInt8] = []

    func send(source: Terminal, data: ArraySlice<UInt8>) {
        bytes.append(contentsOf: data)
    }
}

extension TerminalWindowTests {
    @Test
    func forwardsEachF8PressAndReleaseWithoutAcknowledgingOnRelease() async throws {
        let app = AppFixture(
            shellFixture(
                #"""
                /bin/stty -echo icanon icrnl || exit 1
                printf '\033[>3ukeys-ready\n'
                IFS= read -r keys || exit 1
                bytes=$(printf '%s' "$keys" | /usr/bin/od -An -v -tx1 | /usr/bin/tr -d '[:space:]')
                printf 'keys=<%s>\n' "$bytes"
                """#))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let key = String(try #require(UnicodeScalar(NSF8FunctionKey)))
        let terminal = controller.terminal
        try await waitFor("key fixture") { keyOutput(terminal).contains("keys-ready") }
        try app.type(key, keyCode: UInt16(kVK_F8), in: terminal, modifiers: .function)
        terminal.feed(text: "\u{1B}]7501;state=done\u{7}")
        try app.type(
            key, keyCode: UInt16(kVK_F8), in: terminal, modifiers: .function, eventType: .keyUp)
        #expect(terminal.programStatusRecords.first?.isAcknowledged == false)
        try app.type(key, keyCode: UInt16(kVK_F8), in: terminal, modifiers: .function)
        #expect(terminal.programStatusRecords.first?.isAcknowledged == true)
        try app.type("\r", keyCode: UInt16(kVK_Return), in: controller.terminal)
        try await waitFor("key report") { keyOutput(terminal).contains("keys=<") }
        #expect(keyOutput(terminal).contains("keys=<1b5b31397e1b5b31393b313a337e1b5b31397e>"))
    }

    private func keyOutput(_ terminal: LocalProcessTerminalView) -> String {
        String(decoding: terminal.getBufferAsData(), as: UTF8.self)
    }
}
