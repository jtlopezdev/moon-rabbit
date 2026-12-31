import SwiftTerm

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func splitCommandsRejectAThirdPaneAndSwitchOrientationAfterClose() throws {
        let sessions = CompositionSessions()
        let (app, controller, window) = try AppFixture(splitFixture, makeSession: sessions.make)
            .openWindow()
        let first = controller.terminalView
        let split = try #require(first.superview?.superview as? NSSplitView)
        let commands = try app.splitCommands()

        try app.press(.splitBelow, in: window)
        let below = controller.terminalView
        let frames = split.arrangedSubviews.map(\.frame)
        try app.exerciseDisabledSplitCommands(commands)
        #expect(sessions.created.count == 2 && window.firstResponder === below)
        #expect(!split.isVertical && split.arrangedSubviews.map(\.frame) == frames)

        try app.press(.close, in: window)
        #expect(controller.terminalView === first)
        try app.press(.splitRight, in: window)
        #expect(sessions.created.count == 3 && split.isVertical)
    }

    @Test
    func splitCommandsDisableWhileASheetIsAttached() async throws {
        let (app, controller, window) = try AppFixture(splitFixture).openWindow()
        let commands = try app.splitCommands()
        let sheet = try blockInput(in: window)
        try app.exerciseDisabledSplitCommands(commands)
        #expect(controller.paneViews.count == 1)
        window.endSheet(sheet)
        try await waitFor("the split commands to become available after the sheet closes") {
            commands.first?.menu?.update()
            return commands.allSatisfy(\.isEnabled)
        }
    }

    @Test(arguments: [false, true])
    func splitBelowResizesBothPTYsAndClosesTheFocusedPane(closeTop: Bool) async throws {
        let (app, controller, window) = try AppFixture(splitFixture).openWindow()
        let top = controller.terminal
        try await top.expectSplitGrid(marker: "full")
        let fullGrid = top.terminalDimensions

        try app.press(.splitBelow, in: window)
        let bottom = controller.terminal
        try expectStackedPanes(top: top, bottom: bottom, in: window)
        #expect(
            top.terminalDimensions.rows < fullGrid.rows
                && top.terminalDimensions.cols == fullGrid.cols)
        #expect(
            bottom.terminalDimensions.rows < fullGrid.rows
                && bottom.terminalDimensions.cols == fullGrid.cols)
        try await top.expectSplitGrid(marker: "top")
        try await bottom.expectSplitGrid(marker: "bottom")
        try await resizeDividerBetween(top: top, and: bottom)

        if closeTop { try app.press(.focusOtherPane, in: window) }
        let closing = closeTop ? top : bottom
        let survivor = closeTop ? bottom : top
        try await app.closePane(closing, leaving: survivor, grid: fullGrid, in: window)
        #expect(controller.paneViews == [survivor])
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

    private func resizeDividerBetween(
        top: LocalProcessTerminalView, and bottom: LocalProcessTerminalView
    ) async throws {
        let topGrid = top.terminalDimensions
        let bottomGrid = bottom.terminalDimensions
        let children = [top, bottom]
        let shellPIDs = children.map { $0.process.shellPid }
        let split = try #require(top.superview?.superview as? NSSplitView)
        let divider = try #require(
            split.accessibilitySplitters()?.first as? any NSAccessibilityProtocol)
        try #require(divider.accessibilityRole() == .splitter)
        let position = try #require(divider.accessibilityValue() as? NSNumber)
        let moved = NSNumber(value: position.doubleValue - 52)
        divider.setAccessibilityValue(moved)
        try #require(divider.accessibilityValue() as? NSNumber == moved)
        try await waitFor("the divider to shrink the top and grow the bottom PTY") {
            top.terminalDimensions.rows < topGrid.rows
                && bottom.terminalDimensions.rows > bottomGrid.rows
        }
        #expect(
            top.terminalDimensions.cols == topGrid.cols
                && bottom.terminalDimensions.cols == bottomGrid.cols)
        #expect(children.map { $0.process.shellPid } == shellPIDs && Set(shellPIDs).count == 2)
        try await top.expectSplitGrid(marker: "resized-top")
        try await bottom.expectSplitGrid(marker: "resized-bottom")
    }
}

extension AppFixture {
    fileprivate func splitCommands() throws -> [NSMenuItem] {
        let menu = try #require(application.mainMenu?.item(withTitle: "File")?.submenu)
        return try ["Split Right", "Split Below"].map { try #require(menu.item(withTitle: $0)) }
    }

    fileprivate func exerciseDisabledSplitCommands(_ commands: [NSMenuItem]) throws {
        commands.first?.menu?.update()
        for item in commands {
            #expect(!item.isEnabled)
            let action = try #require(item.action)
            try #require(application.sendAction(action, to: delegate, from: item))
        }
    }

    fileprivate func closePane(
        _ closing: LocalProcessTerminalView, leaving survivor: LocalProcessTerminalView,
        grid: TerminalDimensions, in window: NSWindow
    ) async throws {
        #expect(window.firstResponder === closing)
        let survivorPID = survivor.process.shellPid
        try press(.close, in: window)
        try await eventually(!closing.process.running && survivor.terminalDimensions == grid)
        #expect(window.firstResponder === survivor)
        #expect(window.accessibilityFocusedUIElement as? NSView === survivor)
        #expect(survivor.process.shellPid == survivorPID)
        #expect(closing.window == nil)
        try await survivor.expectSplitGrid(marker: "survived")
    }
}
