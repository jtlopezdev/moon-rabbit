import AppKit
import Carbon.HIToolbox
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func liveThemeChangePreservesTheExistingChildGrid() async throws {
        let app = AppFixture(splitFixture)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let terminal = controller.terminal
        try await expectSplitGrid(terminal, marker: "before")
        let window = try #require(controller.window)
        let title = window.tab.title
        let grid = terminal.terminalDimensions
        let pid = terminal.process.shellPid
        controller.applyTheme(.mercuryMist)
        window.contentView?.layoutSubtreeIfNeeded()
        try await expectSplitGrid(terminal, marker: "after")
        #expect(window.tab.title == title)
        #expect(window.tab.attributedTitle == nil)
        #expect(
            terminal.convert(terminal.bounds, to: nil)
                == window.contentLayoutRect.insetBy(dx: 14, dy: 11))
        #expect(terminal.terminalDimensions == grid)
        #expect(terminal.process.shellPid == pid)
        #expect(splitTranscript(terminal).contains("reply:before:"))
    }
}

extension TerminalWindowTests {
    @Test
    func splitAndCloseResizeTheSurvivingPTY() async throws {
        let app = AppFixture(splitFixture)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let left = controller.terminal
        let attachment = WindowAttachmentProbe(in: left)
        try await expectSplitGrid(left, marker: "full")
        let fullGrid = left.terminalDimensions
        let frame = window.frame
        let pid = left.process.shellPid

        let right = try await openRightPane(app, controller: controller, in: window)
        #expect(left.terminalDimensions.cols < fullGrid.cols)
        #expect(right.terminalDimensions.cols < fullGrid.cols)
        try await expectSplitGrid(left, marker: "left")
        try await expectSplitGrid(right, marker: "right")
        try await resizeSplitWindow(window, left: left, right: right)

        try app.press("w", keyCode: UInt16(kVK_ANSI_W), in: window)
        try await waitFor("right child cleanup and full-width survivor") {
            !right.process.running && left.terminalDimensions == fullGrid
        }
        try expectSurvivingPane(controller, left: left, in: window)
        #expect(attachment.window === window && !attachment.wasDetached)
        #expect(window.frame == frame)
        #expect(left.process.shellPid == pid)
        try await expectSplitGrid(left, marker: "restored")
    }

    @Test
    func repeatingSplitRightKeepsTwoSessions() async throws {
        var sessionCount = 0
        let app = AppFixture(splitFixture) { frame in
            sessionCount += 1
            return SwiftTermSession(frame: frame)
        }
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let right = try await openRightPane(app, controller: controller, in: window)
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
        let app = AppFixture(splitFixture)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let left = controller.terminal
        let right = try await openRightPane(app, controller: controller, in: window)

        try #require(window.makeFirstResponder(left))
        #expect(controller.terminal === left)
        try await typeAndExpectPaneReply("l", keyCode: UInt16(kVK_ANSI_L), in: left, app: app)
        try app.press("=", keyCode: UInt16(kVK_ANSI_Equal), in: window)
        #expect(left.font.pointSize == 14)
        #expect(right.font.pointSize == 13)
        try await expectSplitGrid(left, marker: "zoomed")

        try focusOtherPane(app)
        #expect(controller.terminal === right)
        try await typeAndExpectPaneReply("r", keyCode: UInt16(kVK_ANSI_R), in: right, app: app)
        #expect(!splitTranscript(left).contains("reply:r:"))
        #expect(!splitTranscript(right).contains("reply:l:"))
        try app.press("-", keyCode: UInt16(kVK_ANSI_Minus), in: window)
        #expect(left.font.pointSize == 14)
        #expect(right.font.pointSize == 12)
        try await expectSplitGrid(right, marker: "zoomed")
    }

    private var splitFixture: ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty -echo || exit 1
            printf 'pid:%s\n' "$$"
            while IFS= read -r marker; do printf 'reply:%s:' "$marker"; /bin/stty size; done
            """#)
    }

    private func openRightPane(
        _ app: AppFixture, controller: TerminalWindowController, in window: NSWindow
    ) async throws -> LocalProcessTerminalView {
        let left = controller.terminal
        try await expectSplitChildReady(left)
        let right = try app.splitRight(in: controller)
        #expect(app.delegate.controllers.count == 1)
        try await expectSplitChildReady(right)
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

    private func resizeSplitWindow(
        _ window: NSWindow, left: LocalProcessTerminalView, right: LocalProcessTerminalView
    ) async throws {
        let originalFrame = window.frame
        let leftRows = left.terminalDimensions.rows
        let rightRows = right.terminalDimensions.rows
        var largerFrame = originalFrame
        largerFrame.size.width += 120
        largerFrame.size.height += 120
        window.setFrame(largerFrame, display: false)
        defer { window.setFrame(originalFrame, display: false) }
        try await waitFor("both panes grow with the outer window") {
            left.terminalDimensions.rows > leftRows && right.terminalDimensions.rows > rightRows
        }
        try await expectSplitGrid(left, marker: "wide-l")
        try await expectSplitGrid(right, marker: "wide-r")
    }

    private func expectSurvivingPane(
        _ controller: TerminalWindowController, left: LocalProcessTerminalView, in window: NSWindow
    ) throws {
        try #require(controller.paneViews.count == 1)
        #expect(controller.paneViews.first === left)
        #expect(controller.terminal === left)
        #expect(window.firstResponder === left)
        #expect(window.isVisible)
        #expect(left.process.running)
    }

    private func focusOtherPane(_ app: AppFixture) throws {
        let menu = try #require(app.application.mainMenu?.item(withTitle: "Window")?.submenu)
        let item = try #require(menu.item(withTitle: "Focus Other Pane"))
        let action = try #require(item.action)
        try #require(app.application.sendAction(action, to: item.target, from: item))
    }

    private func typeAndExpectPaneReply(
        _ marker: String, keyCode: UInt16, in terminal: LocalProcessTerminalView, app: AppFixture
    ) async throws {
        try app.type(marker, keyCode: keyCode, in: terminal)
        try app.type("\r", keyCode: UInt16(kVK_Return), in: terminal)
        try await expectSplitReply(terminal, marker: marker)
    }

    private func expectSplitGrid(_ terminal: LocalProcessTerminalView, marker: String) async throws
    {
        try await expectSplitChildReady(terminal)
        terminal.send(txt: "\(marker)\n")
        try await expectSplitReply(terminal, marker: marker)
    }

    private func expectSplitReply(_ terminal: LocalProcessTerminalView, marker: String) async throws
    {
        let grid = terminal.terminalDimensions
        let reply = "reply:\(marker):\(grid.rows) \(grid.cols)\n"
        try await waitFor("PTY reported \(marker) grid") {
            splitTranscript(terminal).contains(reply)
        }
    }

    private func expectSplitChildReady(_ terminal: LocalProcessTerminalView) async throws {
        try await waitFor("PTY printed its own PID") {
            let pid = terminal.process.shellPid
            return pid > 0 && splitTranscript(terminal).contains("pid:\(pid)\n")
        }
    }

    private func splitTranscript(_ terminal: LocalProcessTerminalView) -> String {
        String(decoding: terminal.getBufferAsData(), as: UTF8.self)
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
