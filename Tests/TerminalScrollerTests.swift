import SwiftTerm

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func terminalPanesApplyTheSystemScrollerStyle() async throws {
        let (app, controller, _) = try HostedCommandWindow(shellFixture(scrollerSizeScript))
            .openWindow()
        let left = controller.terminal
        try app.split(.right)
        let right = controller.terminal
        let preferred = NSScroller.preferredScrollerStyle
        let other: NSScroller.Style = preferred == .overlay ? .legacy : .overlay

        for terminal in [left, right] {
            #expect(terminal.scrollerStyle == preferred)
            terminal.scrollerStyle = other
            try await expectPTYSize(of: terminal, marker: "before")
        }
        let previous = [left, right].map { $0.terminalDimensions.cols }
        notifyScrollerPreferenceChanged()
        try await eventually(left.scrollerStyle == preferred && right.scrollerStyle == preferred)
        for (terminal, columns) in zip([left, right], previous) {
            let scroller = try #require(terminal.subviews.compactMap { $0 as? NSScroller }.first)
            #expect(scroller.isHidden == (preferred == .overlay))
            #expect(terminal.terminalDimensions.cols != columns)
            try await expectPTYSize(of: terminal, marker: "after")
        }
    }

    @Test
    func closedSessionIgnoresScrollerPreferenceChanges() throws {
        let controller = try HostedCommandWindow(.waitingForInput).scoped()
            .controller
        let terminal = controller.terminal
        let opposite: NSScroller.Style =
            NSScroller.preferredScrollerStyle == .overlay ? .legacy : .overlay
        terminal.scrollerStyle = opposite

        controller.closeSession()
        try #require(terminal.window != nil)
        notifyScrollerPreferenceChanged()
        #expect(terminal.scrollerStyle == opposite)
    }

    private var scrollerSizeScript: String {
        #"""
        for marker in before after; do
            IFS= read -r line || exit
            printf '%s:' "$marker"
            /bin/stty size
        done
        IFS= read -r line
        """#
    }

    private func expectPTYSize(of terminal: LocalProcessTerminalView, marker: String) async throws {
        let dimensions = terminal.terminalDimensions
        terminal.send(txt: "size\n")
        try await waitFor("the controlled child to report \(marker) dimensions") {
            let text = terminal.transcript
            return text.contains("\(marker):\(dimensions.rows) \(dimensions.cols)")
        }
    }

    private func notifyScrollerPreferenceChanged() {
        NotificationCenter.default.post(
            name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
    }
}
