import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func scrollbackRetainsEarlierBuildOutputAndEvictsOldLines() async throws {
        let child = shellFixture(
            #"""
            /usr/bin/jot -w 'history-%05d' 25000 1
            printf 'history-ready\n'
            IFS= read -r line
            """#)
        let controller = TerminalWindowController()
        let window = try #require(controller.window)
        defer { window.close() }
        controller.open(child)
        let terminal = controller.terminal
        try await waitFor("history output finished") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows).contains("history-ready")
        }
        let live = try #require(
            terminal.terminalContentSnapshot(region: .history(maximumScrollbackRows: 0)))
        let firstRetained = live.liveTopRow - 20_000
        let boundary = try #require(
            terminal.terminalContentSnapshot(
                region: .rows((firstRetained - 1)..<(firstRetained + 1))))
        #expect(boundary.capturedRange == firstRetained..<(firstRetained + 1))
        #expect(boundary.rows.first?.text.hasPrefix("history-") == true)
    }
}
