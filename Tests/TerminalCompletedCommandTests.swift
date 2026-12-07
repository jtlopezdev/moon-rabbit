import Testing

@testable import MoonRabbit
@testable import SwiftTerm

struct TerminalCompletedCommandTests {
    @Test(arguments: [UInt8(0), 1, 17, 127, 255])
    func onlyNonzeroExitStatusesAreFailures(status: UInt8) {
        #expect(TerminalHistory.isFailure(exitStatus: status) == (status > 0))
    }

    @Test(arguments: ["D", "D;", "D;aid=main", "D;256", "D;-1", "D;+1", "D; 1", "D;1x", "D;١"])
    func unknownStatusesNeverBecomeFailures(completion: String) {
        let delegate = HistoryTerminalDelegate()
        let terminal = Terminal(delegate: delegate)
        terminal.feed(text: mark("A;aid=main") + "$ command\r\n" + mark("C"))
        terminal.feed(text: mark(completion) + mark("C") + mark("D;7"))

        #expect(terminal.buffer.lastSemanticCommandRow(matching: { _ in true }) == nil)
    }

    @Test
    func onlyTheMatchingStartedCommandAcceptsCompletion() {
        let delegate = HistoryTerminalDelegate()
        let terminal = Terminal(delegate: delegate)
        terminal.feed(text: mark("A;aid=outer") + "$ outer\r\n" + mark("C;aid=outer"))
        terminal.feed(text: mark("A;aid=inner") + "$ inner\r\n" + mark("D;17;aid=outer"))
        terminal.feed(text: mark("C;aid=outer") + mark("D;18;aid=outer"))
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { _ in true }) == nil)

        terminal.feed(text: mark("C;aid=inner") + mark("C;aid=outer") + mark("D;19;aid=outer"))
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { _ in true }) == nil)
        terminal.feed(text: mark("D;255;aid=inner") + mark("C") + mark("D;0;aid=inner"))
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == 255 }) == 1)
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == 0 }) == nil)
    }

    @Test
    func lateTaggedCompletionCannotClaimAnUntaggedPrompt() {
        let delegate = HistoryTerminalDelegate()
        let terminal = Terminal(delegate: delegate)
        terminal.feed(text: mark("A;aid=outer") + "$ outer\r\n" + mark("C"))
        terminal.feed(text: mark("A") + "$ inner\r\n" + mark("C") + mark("D;17;aid=outer"))
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { _ in true }) == nil)

        terminal.feed(text: mark("D;0"))
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == 0 }) == 1)
    }

    @Test(arguments: ["A", "B", "P"])
    func shellIdentityCanArriveAfterThePromptOpens(action: String) {
        let delegate = HistoryTerminalDelegate()
        let terminal = Terminal(delegate: delegate)
        terminal.feed(text: mark("A") + "prompt> \r" + mark("\(action);aid=main"))
        terminal.feed(text: "prompt> command\r\n" + mark("C") + mark("D;17;aid=other"))
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { _ in true }) == nil)

        terminal.feed(text: mark("D;0;aid=main"))
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == 0 }) == 0)
    }

    @Test
    func newestFailureFollowsCommandOrderWhenTheCursorMovesUp() {
        let delegate = HistoryTerminalDelegate()
        let terminal = Terminal(delegate: delegate)
        terminal.feed(text: "heading\r\n\r\n" + mark("A") + "older" + mark("C") + mark("D;17"))
        terminal.feed(text: "\u{1B}[H" + mark("A") + "newest" + mark("C") + mark("D;255"))

        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == 17 }) == 2)
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == 255 }) == 0)
        #expect(terminal.buffer.lastSemanticCommandRow(matching: TerminalHistory.isFailure) == 0)
    }

    @Test
    func anAbortedInputCannotAcquireACompletion() {
        let delegate = HistoryTerminalDelegate()
        let terminal = Terminal(delegate: delegate)
        terminal.feed(text: mark("A;aid=main") + "$ canceled" + mark("B"))
        terminal.feed(text: mark("D;7;aid=main") + mark("C") + mark("D;17;aid=main"))
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { _ in true }) == nil)

        terminal.feed(text: "\r\n" + mark("A") + mark("D") + "$ command" + mark("C") + mark("D;1"))
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == 1 }) == 1)
    }

    @Test
    func bothCompletionsSurviveWhenReflowMergesTheirPromptRows() {
        let delegate = HistoryTerminalDelegate()
        let terminal = Terminal(delegate: delegate, options: TerminalOptions(cols: 20, rows: 6))
        terminal.feed(text: mark("P") + "$ older" + mark("C") + mark("D;17"))
        terminal.feed(text: String(repeating: "o", count: 14) + "\u{1B}[1G")
        terminal.feed(text: mark("P") + "$ latest" + mark("C") + mark("D;255"))
        terminal.feed(text: "\r\n" + mark("A") + "$ ready")
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == 17 }) == 0)
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == 255 }) == 1)

        terminal.resize(cols: 40, rows: 6)
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == 17 }) == 0)
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == 255 }) == 0)
        terminal.resize(cols: 20, rows: 6)
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == 17 }) == 0)
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == 255 }) == 1)
    }

    @Test
    func newSecondaryPromptReplacesTheCommandAtTheSamePosition() {
        let delegate = HistoryTerminalDelegate()
        let terminal = Terminal(delegate: delegate)
        terminal.feed(text: mark("N;k=s") + "$ failure" + mark("C") + mark("D;17"))
        terminal.feed(text: "\r" + mark("N;k=s") + "$ success" + mark("C") + mark("D;0"))

        #expect(terminal.buffer.lastSemanticCommandRow(matching: TerminalHistory.isFailure) == nil)
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == 0 }) == 0)
    }

    @Test(arguments: [false, true])
    func columnRestrictedLineDeletionDiscardsTheCommandAnchor(completed: Bool) {
        let delegate = HistoryTerminalDelegate()
        let terminal = Terminal(delegate: delegate, options: TerminalOptions(cols: 40, rows: 8))
        terminal.feed(text: "\u{1B}[?69h\u{1B}[4;30s\u{1B}[2;7r\u{1B}[7;4H")
        terminal.feed(text: mark("P") + "$ failure" + mark("C"))
        if completed { terminal.feed(text: mark("D;17")) }
        let originalRow = terminal.buffer.lastSemanticCommandRow(matching: { $0 == 17 })
        #expect(originalRow == (completed ? 6 : nil))

        terminal.feed(text: "\u{1B}[7;4H\u{1B}[1M" + mark("D;17"))
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { _ in true }) == nil)
    }

    @Test
    func newPromptStartsNormallyAtADeletedPendingPromptPosition() {
        let delegate = HistoryTerminalDelegate()
        let terminal = Terminal(delegate: delegate, options: TerminalOptions(cols: 40, rows: 8))
        terminal.feed(text: "\u{1B}[?69h\u{1B}[4;30s\u{1B}[2;7r\u{1B}[7;4H")
        terminal.feed(text: mark("A") + "$ pending" + mark("B"))
        terminal.feed(text: "\u{1B}[7;4H\u{1B}[1M")
        terminal.feed(text: mark("A") + "$ new" + mark("C") + mark("D;17"))

        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == 17 }) == 6)
    }

    @Test
    func restrictedDeletionChecksTheActiveGroupWhenAPromptSharesItsRow() {
        let delegate = HistoryTerminalDelegate()
        let terminal = Terminal(delegate: delegate, options: TerminalOptions(cols: 40, rows: 8))
        terminal.feed(text: "\u{1B}[?69h\u{1B}[4;30s\u{1B}[2;7r\u{1B}[7;1H")
        terminal.feed(text: mark("P") + "old" + mark("C") + mark("D;17"))
        terminal.feed(text: "\u{1B}[7;4H" + mark("N;k=s") + "$ active" + mark("C"))
        terminal.feed(text: "\u{1B}[7;4H\u{1B}[1M" + mark("D;255"))

        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == 17 }) == 6)
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == 255 }) == nil)
    }

    @Test
    func completionMovesWithItsPromptAndDisappearsWhenItIsEvicted() {
        let delegate = HistoryTerminalDelegate()
        let terminal = Terminal(
            delegate: delegate, options: TerminalOptions(cols: 40, rows: 6, scrollback: 16))
        terminal.feed(text: String(repeating: "long wrapped line ", count: 4) + "\r\n")
        terminal.feed(text: mark("A") + "$ command\r\n" + mark("C") + "output\r\n")
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { _ in true }) == nil)
        terminal.resize(cols: 20, rows: 6)
        terminal.feed(text: mark("D;17"))
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == 17 }) == 4)
        terminal.resize(cols: 40, rows: 6)
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == 17 }) == 2)

        terminal.feed(text: String(repeating: "plain output\r\n", count: 40))
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == 17 }) == nil)
    }

    private func mark(_ body: String) -> String {
        "\u{1B}]133;\(body)\u{7}"
    }
}

extension TerminalCompletedCommandTests {
    @Test
    func fishPromptAndCommandMetadataPreserveTheExitStatus() {
        let delegate = HistoryTerminalDelegate()
        let terminal = Terminal(delegate: delegate)
        terminal.feed(text: mark("A;click_events=1") + "fish> " + mark("B") + "false\r\n")
        terminal.feed(text: mark("C;cmdline_url=false") + mark("D;1"))
        #expect(terminal.buffer.lastSemanticCommandRow(matching: TerminalHistory.isFailure) == 0)
    }
}

private final class HistoryTerminalDelegate: TerminalDelegate {
    func send(source: Terminal, data: ArraySlice<UInt8>) {}
}
