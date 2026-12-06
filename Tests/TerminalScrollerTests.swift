import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func terminalPanesApplyTheSystemScrollerStyle() async throws {
        let app = AppFixture(shellFixture(scrollerSizeScript))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let left = controller.terminal
        let right = try app.splitRight(in: controller)
        let preferred = NSScroller.preferredScrollerStyle
        let other: NSScroller.Style = preferred == .overlay ? .legacy : .overlay

        for terminal in [left, right] {
            #expect(terminal.scrollerStyle == preferred)
            terminal.scrollerStyle = other
            try await expectPTYSize(of: terminal, marker: "before")
        }
        let previous = [left, right].map { $0.terminalDimensions.cols }
        notifyScrollerPreferenceChanged()
        try await waitFor("both panes to apply the system style") {
            left.scrollerStyle == preferred && right.scrollerStyle == preferred
        }
        for (terminal, columns) in zip([left, right], previous) {
            let scroller = try #require(terminal.subviews.compactMap { $0 as? NSScroller }.first)
            #expect(scroller.isHidden == (preferred == .overlay))
            #expect(terminal.terminalDimensions.cols != columns)
            try await expectPTYSize(of: terminal, marker: "after")
        }
    }

    @Test
    func closedSessionIgnoresScrollerPreferenceChanges() throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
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
            let text = String(decoding: terminal.getBufferAsData(), as: UTF8.self)
            return text.contains("\(marker):\(dimensions.rows) \(dimensions.cols)")
        }
    }

    private func notifyScrollerPreferenceChanged() {
        NotificationCenter.default.post(
            name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
    }
}
