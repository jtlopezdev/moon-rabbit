import Carbon.HIToolbox
import SwiftTerm

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func liveThemeChangePreservesTheExistingChildGrid() async throws {
        let (app, controller, _) = try HostedCommandWindow(splitFixture).openWindow()
        let terminal = controller.terminal
        try await terminal.expectSplitGrid(marker: "before")
        let window = app.window
        let title = window.tab.title
        let grid = terminal.terminalDimensions
        let pid = terminal.process.shellPid
        controller.applyTheme(.mercuryMist)
        window.contentView?.layoutSubtreeIfNeeded()
        try await terminal.expectSplitGrid(marker: "after")
        #expect(window.tab.title == title)
        #expect(window.tab.attributedTitle?.string == title)
        #expect(
            terminal.convert(terminal.bounds, to: nil)
                == window.contentLayoutRect.insetBy(dx: 14, dy: 11))
        #expect(terminal.terminalDimensions == grid)
        #expect(terminal.process.shellPid == pid)
        #expect(terminal.transcript.contains("reply:before:"))
    }

    @Test
    func splitAndCloseResizeTheSurvivingPTY() async throws {
        let (app, controller, window) = try AppFixture(splitFixture).openWindow()
        let left = controller.terminal
        let attachment = WindowAttachmentProbe(in: left)
        try await left.expectSplitGrid(marker: "full")
        let fullGrid = left.terminalDimensions
        let frame = window.frame
        let pid = left.process.shellPid

        let right = try await app.openRightPane(controller: controller, in: window)
        #expect(left.terminalDimensions.cols < fullGrid.cols)
        #expect(right.terminalDimensions.cols < fullGrid.cols)
        try await left.expectSplitGrid(marker: "left")
        try await right.expectSplitGrid(marker: "right")
        try await left.resizeSplitWindow(window, right: right)

        try app.press(.close, in: window)
        try await eventually(!right.process.running && left.terminalDimensions == fullGrid)
        try controller.expectSurvivingPane(left: left, in: window)
        #expect(attachment.window === window && !attachment.wasDetached)
        #expect(window.frame == frame)
        #expect(left.process.shellPid == pid)
        try await left.expectSplitGrid(marker: "restored")
    }

    @Test
    func repeatingSplitRightKeepsTwoSessions() async throws {
        var sessionCount = 0
        let (app, controller, window) = try AppFixture(splitFixture) { frame in
            sessionCount += 1
            return SwiftTermSession(frame: frame)
        }.openWindow()
        let right = try await app.openRightPane(controller: controller, in: window)
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "d",
                charactersIgnoringModifiers: "d", isARepeat: false, keyCode: UInt16(kVK_ANSI_D)))

        _ = app.application.mainMenu?.performKeyEquivalent(with: event)
        #expect(sessionCount == 2)
        #expect(controller.paneViews.count == 2)
        #expect(controller.terminal === right)
    }

    @Test
    func splitFocusRoutesKeyboardInputAndZoomToThatPane() async throws {
        let (app, controller, window) = try AppFixture(splitFixture).openWindow()
        let left = controller.terminal
        let right = try await app.openRightPane(controller: controller, in: window)

        try app.press(.focusOtherPane, in: window)
        #expect(controller.terminal === left)
        try await app.typeRepeatedKeyAndExpectReply(
            "l", keyCode: UInt16(kVK_ANSI_L), in: left)
        try app.press("=", keyCode: UInt16(kVK_ANSI_Equal), in: window)
        #expect(left.font.pointSize == 14)
        #expect(right.font.pointSize == 13)
        try await left.expectSplitGrid(marker: "zoomed")

        try app.press(.focusOtherPane, in: window)
        #expect(controller.terminal === right)
        try await app.typeRepeatedKeyAndExpectReply(
            "r", keyCode: UInt16(kVK_ANSI_R), in: right)
        #expect(!left.transcript.contains("reply:rr:"))
        #expect(!right.transcript.contains("reply:ll:"))
        try app.press("-", keyCode: UInt16(kVK_ANSI_Minus), in: window)
        #expect(left.font.pointSize == 14)
        #expect(right.font.pointSize == 12)
        try await right.expectSplitGrid(marker: "zoomed")
    }
}

private final class WindowAttachmentProbe: NSView {
    private(set) var wasDetached = false

    init(in view: NSView) {
        super.init(frame: .zero)
        view.addSubview(self)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { wasDetached = true }
    }
}

let splitFixture = shellFixture(
    #"""
    /bin/stty -echo || exit 1
    printf 'pid:%s\n' "$$"
    while IFS= read -r marker; do printf 'reply:%s:' "$marker"; /bin/stty size; done
    """#)

extension AppFixture {
    fileprivate func openRightPane(controller: TerminalWindowController, in window: NSWindow)
        async throws -> LocalProcessTerminalView
    {
        let left = controller.terminal
        try await left.expectSplitChildReady()
        let right = try splitRight(in: controller)
        #expect(delegate.controllers.count == 1)
        try await right.expectSplitChildReady()
        #expect(right.process.shellPid != left.process.shellPid)
        #expect(window.firstResponder === right)
        try #require(controller.paneViews.count == 2)
        #expect(controller.paneViews.first === left)
        #expect(controller.paneViews.last === right)
        #expect(abs(left.frame.width - right.frame.width) <= 1)
        #expect(
            left.convert(left.bounds, to: nil).maxX <= right.convert(right.bounds, to: nil).minX)
        return right
    }

    fileprivate func typeRepeatedKeyAndExpectReply(
        _ key: String, keyCode: UInt16, in terminal: LocalProcessTerminalView
    ) async throws {
        try type(key, keyCode: keyCode, in: terminal)
        try type(key, keyCode: keyCode, in: terminal)
        try type(.enter, in: terminal)
        try await terminal.expectSplitReply(marker: key + key)
    }
}

extension LocalProcessTerminalView {
    fileprivate func resizeSplitWindow(_ window: NSWindow, right: LocalProcessTerminalView)
        async throws
    {
        let originalFrame = window.frame
        let leftRows = terminalDimensions.rows
        let rightRows = right.terminalDimensions.rows
        var largerFrame = originalFrame
        largerFrame.size.width += 120
        largerFrame.size.height += 120
        window.setFrame(largerFrame, display: false)
        defer { window.setFrame(originalFrame, display: false) }
        try await waitFor("both panes grow with the outer window") {
            terminalDimensions.rows > leftRows && right.terminalDimensions.rows > rightRows
        }
        try await expectSplitGrid(marker: "wide-l")
        try await right.expectSplitGrid(marker: "wide-r")
    }

    func expectSplitGrid(marker: String) async throws {
        try await expectSplitChildReady()
        send(txt: "\(marker)\n")
        try await expectSplitReply(marker: marker)
    }

    fileprivate func expectSplitReply(marker: String) async throws {
        let grid = terminalDimensions
        let reply = "reply:\(marker):\(grid.rows) \(grid.cols)\n"
        try await expectOutput(reply, in: transcript)
    }

    fileprivate func expectSplitChildReady() async throws {
        try await waitFor("PTY printed its own PID") {
            let pid = process.shellPid
            return pid > 0 && transcript.contains("pid:\(pid)\n")
        }
    }
}

extension TerminalWindowController {
    fileprivate func expectSurvivingPane(left: LocalProcessTerminalView, in window: NSWindow) throws
    {
        try #require(paneViews.count == 1)
        #expect(paneViews.first === left)
        #expect(terminal === left)
        #expect(window.firstResponder === left)
        #expect(window.isVisible)
        #expect(left.process.running)
    }
}
