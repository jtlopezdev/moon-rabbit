import AppKit
import Carbon.HIToolbox
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func splitCommandsRejectAThirdPaneAndSwitchOrientationAfterClose() throws {
        let sessions = CompositionSessions()
        let app = AppFixture(splitFixture, makeSession: sessions.make)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let first = controller.terminalView
        let split = try #require(first.superview?.superview as? NSSplitView)
        let commands = try splitCommands(in: app)

        try pressSplitBelow(in: window, app: app)
        let below = controller.terminalView
        let frames = split.arrangedSubviews.map(\.frame)
        try exerciseDisabledSplitCommands(commands, in: app)
        #expect(sessions.created.count == 2 && window.firstResponder === below)
        #expect(!split.isVertical && split.arrangedSubviews.map(\.frame) == frames)

        try app.press("w", keyCode: UInt16(kVK_ANSI_W), in: window)
        #expect(controller.terminalView === first)
        try app.press("d", keyCode: UInt16(kVK_ANSI_D), in: window)
        #expect(sessions.created.count == 3 && split.isVertical)
    }

    @Test
    func splitCommandsDisableWhileASheetIsAttached() async throws {
        let app = AppFixture(splitFixture)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let commands = try splitCommands(in: app)
        let alert = NSAlert()
        alert.beginSheetModal(for: window, completionHandler: nil)
        let sheet = try #require(window.attachedSheet)
        defer { if window.attachedSheet === sheet { window.endSheet(sheet) } }
        try exerciseDisabledSplitCommands(commands, in: app)
        #expect(controller.paneViews.count == 1)
        window.endSheet(sheet)
        try await waitFor("the split commands to become available after the sheet closes") {
            commands.first?.menu?.update()
            return commands.allSatisfy(\.isEnabled)
        }
    }

    private func splitCommands(in app: AppFixture) throws -> [NSMenuItem] {
        let menu = try #require(app.application.mainMenu?.item(withTitle: "File")?.submenu)
        return try ["Split Right", "Split Below"].map { try #require(menu.item(withTitle: $0)) }
    }

    private func exerciseDisabledSplitCommands(_ commands: [NSMenuItem], in app: AppFixture) throws
    {
        commands.first?.menu?.update()
        for item in commands {
            #expect(!item.isEnabled)
            let action = try #require(item.action)
            try #require(app.application.sendAction(action, to: app.delegate, from: item))
        }
    }

    @Test(arguments: [false, true])
    func splitBelowDragsTheDividerAndClosesTheFocusedPane(closeTop: Bool) async throws {
        let app = AppFixture(splitFixture)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let top = controller.terminal
        try await expectSplitGrid(top, marker: "full")
        let fullGrid = top.terminalDimensions

        try pressSplitBelow(in: window, app: app)
        let bottom = controller.terminal
        try expectStackedPanes(top: top, bottom: bottom, in: window)
        #expect(
            top.terminalDimensions.rows < fullGrid.rows
                && top.terminalDimensions.cols == fullGrid.cols)
        #expect(
            bottom.terminalDimensions.rows < fullGrid.rows
                && bottom.terminalDimensions.cols == fullGrid.cols)
        try await expectSplitGrid(top, marker: "top")
        try await expectSplitGrid(bottom, marker: "bottom")
        try await dragDividerBetween(top: top, and: bottom, in: window, app: app)

        if closeTop { try app.pressFocusPaneShortcut(in: window) }
        let closing = closeTop ? top : bottom
        let survivor = closeTop ? bottom : top
        try await closePane(closing, leaving: survivor, grid: fullGrid, in: window, app: app)
        #expect(controller.paneViews == [survivor])
    }

    private func closePane(
        _ closing: LocalProcessTerminalView, leaving survivor: LocalProcessTerminalView,
        grid: TerminalDimensions, in window: NSWindow, app: AppFixture
    ) async throws {
        #expect(window.firstResponder === closing)
        let survivorPID = survivor.process.shellPid
        try app.press("w", keyCode: UInt16(kVK_ANSI_W), in: window)
        try await waitFor("the focused pane to close and the survivor to fill the window") {
            !closing.process.running && survivor.terminalDimensions == grid
        }
        #expect(window.firstResponder === survivor)
        #expect(survivor.process.shellPid == survivorPID)
        #expect(closing.window == nil)
        try await expectSplitGrid(survivor, marker: "survived")
    }

    private func pressSplitBelow(in window: NSWindow, app: AppFixture) throws {
        try app.press("D", keyCode: UInt16(kVK_ANSI_D), in: window, modifiers: [.command, .shift])
    }

    private func expectStackedPanes(
        top: LocalProcessTerminalView, bottom: LocalProcessTerminalView, in window: NSWindow
    ) throws {
        let split = try #require(top.superview?.superview as? NSSplitView)
        #expect(split.arrangedSubviews.count == 2 && !split.isVertical)
        #expect(bottom !== top && window.firstResponder === bottom)
        let upper = top.convert(top.bounds, to: nil)
        let lower = bottom.convert(bottom.bounds, to: nil)
        #expect(upper.minY > lower.maxY && upper.minX == lower.minX && upper.width == lower.width)
        #expect(abs(upper.height - lower.height) <= 1)
    }

    private func dragDividerBetween(
        top: LocalProcessTerminalView, and bottom: LocalProcessTerminalView,
        in window: NSWindow, app: AppFixture
    ) async throws {
        let topGrid = top.terminalDimensions
        let bottomGrid = bottom.terminalDimensions
        let children = [top, bottom]
        let shellPIDs = children.map { $0.process.shellPid }
        let upper = top.convert(top.bounds, to: nil)
        let lower = bottom.convert(bottom.bounds, to: nil)
        let origin = NSPoint(x: upper.midX, y: (upper.minY + lower.maxY) / 2)
        let endpoint = NSPoint(x: origin.x, y: origin.y + 52)
        let split = try #require(top.superview?.superview as? NSSplitView)
        let prior = split.arrangedSubviews.map(\.frame)
        try dragSplitDivider(split, from: origin, to: endpoint, in: window, app: app)
        try #require(
            split.arrangedSubviews.map(\.frame) != prior, "The native divider did not move")
        try await waitFor("the native drag to shrink the top and grow the bottom PTY") {
            top.terminalDimensions.rows < topGrid.rows
                && bottom.terminalDimensions.rows > bottomGrid.rows
        }
        #expect(
            top.terminalDimensions.cols == topGrid.cols
                && bottom.terminalDimensions.cols == bottomGrid.cols)
        #expect(children.map { $0.process.shellPid } == shellPIDs && Set(shellPIDs).count == 2)
        try await expectSplitGrid(top, marker: "dragged-top")
        try await expectSplitGrid(bottom, marker: "dragged-bottom")
    }

    private func dragSplitDivider(
        _ split: NSSplitView, from origin: NSPoint, to endpoint: NSPoint, in window: NSWindow,
        app: AppFixture
    ) throws {
        window.makeKeyAndOrderFront(nil)
        let parent = try #require(split.superview)
        try #require(split.hitTest(parent.convert(origin, from: nil)) === split)
        let down = try splitMouseEvent(.leftMouseDown, at: origin, in: window)
        let drag = try splitMouseEvent(.leftMouseDragged, at: endpoint, in: window)
        let up = try splitMouseEvent(.leftMouseUp, at: endpoint, in: window)
        // AppKit tracks the divider synchronously until the mouse-up.
        app.application.postEvent(up, atStart: true)
        app.application.postEvent(drag, atStart: true)
        split.mouseDown(with: down)
    }

    private func splitMouseEvent(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow)
        throws -> NSEvent
    {
        try #require(
            NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
    }
}
