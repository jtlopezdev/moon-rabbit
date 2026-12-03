import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

struct TerminalTextZoomTests {
    @Test(arguments: [
        (TerminalTextZoom.increase, 13, 14),
        (.increase, 32, 32),
        (.decrease, 13, 12),
        (.decrease, 9, 9),
        (.reset, 32, 13),
        (.reset, 13, 13),
    ])
    func calculatesTheNextTextSize(_ zoom: TerminalTextZoom, current: Int, expected: Int) {
        #expect(zoom.size(after: current) == expected)
    }
}

extension TerminalWindowTests {
    @Test
    func textZoomShortcutsAffectOnlyTheActiveTab() throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first)
        let firstWindow = try #require(first.window)
        try app.press("t", keyCode: 17, in: firstWindow)
        let tab = try #require(app.delegate.controllers.last)
        let window = try #require(tab.window)
        #expect(tab !== first)

        try app.press("+", keyCode: 24, in: window, modifiers: [.command, .shift])
        #expect(tab.terminal.font.pointSize == 14)
        try app.press("=", keyCode: 24, in: window)
        #expect(tab.terminal.font.pointSize == 15)
        try app.press("-", keyCode: 27, in: window)
        #expect(tab.terminal.font.pointSize == 14)
        #expect(first.terminal.font.pointSize == 13)
        try app.press("0", keyCode: 29, in: window)
        #expect(tab.terminal.font.pointSize == 13)
    }

    @Test
    func textZoomResizesTheRunningShellWithoutChangingTheWindowFrame() async throws {
        let plan = shellFixture(
            #"""
            printf 'zoom-ready\n'
            while IFS= read -r marker; do printf '%s:' "$marker"; /bin/stty size; done
            """#)
        let app = AppFixture(plan)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let terminal = controller.terminal
        let frame = window.frame
        try await waitFor("the test shell to start") {
            self.zoomTranscript(terminal).contains("zoom-ready")
        }
        let initial = terminal.terminalDimensions
        try await expectChildGrid(terminal, marker: "initial")

        try app.press("=", keyCode: 24, in: window)
        let enlarged = terminal.terminalDimensions
        #expect(enlarged.cols < initial.cols)
        try await expectChildGrid(terminal, marker: "enlarged")
        try app.press("0", keyCode: 29, in: window)
        #expect(terminal.terminalDimensions == initial)
        try await expectChildGrid(terminal, marker: "restored")
        #expect(window.frame == frame)
        #expect(zoomTranscript(terminal).contains("zoom-ready"))
    }

    private func expectChildGrid(_ terminal: LocalProcessTerminalView, marker: String) async throws
    {
        let size = terminal.terminalDimensions
        terminal.send(txt: "\(marker)\n")
        try await waitFor("the live PTY to report the \(marker) grid") {
            self.zoomTranscript(terminal).contains("\(marker):\(size.rows) \(size.cols)")
        }
    }

    private func zoomTranscript(_ terminal: LocalProcessTerminalView) -> String {
        String(decoding: terminal.getBufferAsData(), as: UTF8.self)
    }
}
