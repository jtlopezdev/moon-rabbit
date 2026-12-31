@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func terminalPanesApplyTheSystemScrollerStyle() async throws {
        let (app, controller, _) = try HostedCommandWindow(shellFixture(scrollerSizeScript))
            .openWindow()
        let left = controller.terminal
        try app.split(.right)
        let right = controller.terminal
        let panes = [left, right]
        let before = panes.map { $0.session.machine.size }
        for terminal in panes {
            try await expectPTYSize(of: terminal, marker: "before")
        }
        notifyScrollerPreferenceChanged()
        await drainTerminalCallbacks()
        for (terminal, size) in zip(panes, before) {
            // The full rectangle belongs to the grid. A system scroller
            // preference change must not steal any columns from its child.
            #expect(terminal.enclosingScrollView == nil)
            #expect(terminal.session.machine.size == size)
            try await expectPTYSize(of: terminal, marker: "after")
        }
    }

    @Test
    func closedSessionIgnoresScrollerPreferenceChanges() throws {
        let controller = try HostedCommandWindow(.waitingForInput).scoped().controller
        let terminal = controller.terminal
        let session = terminal.session
        let size = session.machine.size
        controller.closeSession()
        try #require(terminal.window != nil && session.isClosed)
        notifyScrollerPreferenceChanged()
        #expect(session.machine.size == size)
        #expect(terminal.onResize == nil)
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

    private func expectPTYSize(of terminal: PrismTerminalView, marker: String) async throws {
        let dimensions = terminal.terminalDimensions
        terminal.send(txt: "size\n")
        try await waitFor("the controlled child to report \(marker) dimensions") {
            let text = terminal.transcript
            return text.contains("\(marker):\(dimensions.rows) \(dimensions.cols)")
        }
    }

    func notifyScrollerPreferenceChanged() {
        NotificationCenter.default.post(
            name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
    }
}
