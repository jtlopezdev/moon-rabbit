import SwiftTerm
import Testing

struct ProgramStatusInputTests {
    @Test(arguments: ["click_events=1", "cl=line"])
    func semanticPromptClickReportsUserInputOnlyIfItSendsBytes(mode: String) throws {
        let recorder = InputRecorder()
        let terminal = Terminal(delegate: recorder, options: TerminalOptions(cols: 20, rows: 4))
        terminal.feed(
            text: "\u{1B}]133;A;\(mode)\u{7}>\u{1B}]133;B\u{7}hi")
        #expect(!terminal.handleSemanticPromptClick(at: Position(col: 1, row: 1)))
        #expect(recorder.bytes.isEmpty)
        #expect(recorder.userInputs == 0)

        try #require(terminal.handleSemanticPromptClick(at: Position(col: 1, row: 0)))
        let expected = mode == "click_events=1" ? "\u{1B}[<0;2;1M" : "\u{1B}[D\u{1B}[D"
        #expect(String(decoding: recorder.bytes, as: UTF8.self) == expected)
        #expect(recorder.userInputs == 1)
    }

    @Test
    func automaticFocusReportsAreNotUserInput() {
        let recorder = InputRecorder()
        let terminal = Terminal(delegate: recorder)
        terminal.feed(text: "\u{1B}[?1004h")
        terminal.setTerminalFocus(false)
        terminal.setTerminalFocus(true)

        #expect(String(decoding: recorder.bytes.suffix(6), as: UTF8.self) == "\u{1B}[O\u{1B}[I")
        #expect(recorder.userInputs == 0)
    }
}

private final class InputRecorder: TerminalDelegate {
    private(set) var bytes: [UInt8] = []
    private(set) var userInputs = 0

    func send(source: Terminal, data: ArraySlice<UInt8>) {
        bytes.append(contentsOf: data)
    }

    func terminalDidReceiveUserInput(source: Terminal) {
        userInputs += 1
    }
}
