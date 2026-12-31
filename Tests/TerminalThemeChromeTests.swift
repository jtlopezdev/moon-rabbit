@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [SplitDirection.right, .below])
    func splitDividerTracksFocus(direction: SplitDirection) throws {
        let (app, controller, window) = try HostedCommandWindow(
            themePlan, makeSession: CompositionSessions().make
        ).openWindow()
        let first = controller.terminalView
        let split = try #require(first.superview?.superview as? NSSplitView)
        #expect(split.arrangedSubviews.count == 1)
        try app.splitByShortcut(direction)
        let second = controller.terminalView
        try #require(second !== first && window.firstResponder === second)
        try #require(split.isVertical == (direction == .right))
        try #require(split.arrangedSubviews.count == 2)
        try #require(split.dividerThickness == 10)
        let edge = try dividerColor(split, leading: false)
        try app.focusOtherPane()
        try #require(window.firstResponder === first)
        #expect(try dividerColor(split, leading: true) == edge)
        if direction == .right {
            controller.applyTheme(.mercuryMist)
            #expect(try dividerColor(split, leading: true) != edge)
            for view in [first, second] {
                #expect(view.frame == view.superview?.bounds.insetBy(dx: 14, dy: 11))
            }
            try expectNativeDividerWidth(split)
        }
    }

    func focusedThemeSplit() throws -> (TerminalWindow, CompositionSession, CompositionSession) {
        let sessions = CompositionSessions()
        let app = try HostedCommandWindow(themePlan, makeSession: sessions.make).scoped()
        let left = try #require(sessions.created.first)
        try app.splitByShortcut(.right)
        try #require(sessions.created.count == 2)
        let right = try #require(sessions.created.last)
        try #require(app.window.firstResponder === right.view)
        return (app.window, left, right)
    }

    @Test
    func nativePresentationFollowsFocusAndRoutesOnlyRelevantSessionEvents() async throws {
        let (window, left, right) = try focusedThemeSplit()
        try await expectSplitPresentation(in: window, left: left, right: right)
        try #require(window.makeFirstResponder(right.view))
        let split = try #require(right.view.superview?.superview as? NSSplitView)
        right.changeBackground(to: .red)

        // Set window-owned presentation distinct from the active pane's current values.
        window.setFocusedPane(left.view)
        window.backgroundColor = .blue
        let divider = try dividerColor(split, leading: true)
        try await expectRoutedSessionPresentation(in: window, from: right)
        #expect(try dividerColor(split, leading: true) == divider)
        #expect(window.firstResponder === right.view)
    }

    private func expectSplitPresentation(
        in window: TerminalWindow, left: CompositionSession, right: CompositionSession
    ) async throws {
        right.onEvent?(.titleChanged("Right logs"))
        right.changeBackground(to: .blue)
        left.onEvent?(.titleChanged("Left logs"))
        left.changeBackground(to: .red)
        await drainTerminalCallbacks()
        #expect(window.firstResponder === right.view)
        #expect(window.title == "Right logs")
        #expect(window.backgroundColor == .blue)

        // Focus can change before the new background's observation reaches the window.
        left.backgroundColor = .green
        try #require(window.makeFirstResponder(left.view))
        #expect(window.title == "Left logs")
        #expect(window.backgroundColor == .green)
    }

    private func expectRoutedSessionPresentation(
        in window: TerminalWindow, from session: CompositionSession
    ) async throws {
        window.title = "Existing window title"
        session.latestProgramStatuses = [
            ProgramStatus(id: "", state: .blocked, isAcknowledged: false)
        ]
        session.onEvent?(.programStatusesChanged)
        let badge = try #require(window.tab.accessoryView)
        #expect(badge.accessibilityLabel() == "Needs Input · Right pane")
        #expect(window.title == "Existing window title")
        #expect(window.backgroundColor == .blue)

        window.backgroundColor = .blue
        session.onEvent?(.titleChanged("Build logs"))
        await drainTerminalCallbacks()
        #expect(window.title == "Build logs")
        #expect(window.backgroundColor == .blue)
        #expect(window.tab.accessoryView === badge)

        window.title = "Existing window title"
        session.changeBackground(to: .green)
        #expect(window.backgroundColor == .green)
        #expect(window.title == "Existing window title")
        #expect(window.tab.accessoryView === badge)

        window.backgroundColor = .blue
        session.exit(7)
        #expect(window.title == "Moon Rabbit — Shell exited (status 7)")
        #expect(window.tab.accessoryView == nil)
        #expect(window.backgroundColor == .blue)
    }

    private func expectNativeDividerWidth(_ split: NSSplitView) throws {
        let left = try #require(split.arrangedSubviews.first?.frame)
        let right = try #require(split.arrangedSubviews.last?.frame)
        #expect(right.minX - left.maxX == split.dividerThickness)
    }

    private func dividerColor(_ split: NSSplitView, leading: Bool) throws -> NSColor {
        let first = try #require(split.arrangedSubviews.first)
        let vertical = split.isVertical
        let y = split.isFlipped ? first.frame.maxY : first.frame.minY - 10
        let rect =
            vertical
            ? NSRect(x: first.frame.maxX, y: 0, width: 10, height: 4)
            : NSRect(x: 0, y: y, width: 4, height: 10)
        let pixels = try renderDivider(split, in: rect)
        func pixel(_ offset: Int) throws -> NSColor {
            let row = split.isFlipped ? 9 - offset : offset
            return try #require(pixels.colorAt(x: vertical ? offset : 2, y: vertical ? 2 : row))
        }
        for offset in 0..<10 {
            #expect(
                try pixel(offset).alphaComponent == ((leading ? offset < 3 : offset >= 7) ? 1 : 0))
        }
        return try pixel(leading ? 0 : 9)
    }
}

private let themePlan = ShellLaunchPlan.login(shell: "/bin/sh", homeDirectory: "/private/tmp")

extension NSWindow {
    @discardableResult
    func expectTitlebarBackground(_ theme: TerminalTheme) throws -> NSView {
        #expect(titlebarAppearsTransparent)
        let content = try #require(contentView)
        content.layoutSubtreeIfNeeded()
        let height = content.bounds.maxY - content.safeAreaRect.maxY
        try #require(height > 0)
        let area = content.bounds.divided(atDistance: height, from: .maxYEdge).slice
        let backing = try #require(content.subviews.first { $0.frame == area })
        #expect(!backing.isHiddenOrHasHiddenAncestor)
        #expect(!backing.isAccessibilityElement())
        #expect(backing.hitTest(NSPoint(x: area.midX, y: area.midY)) == nil)
        // AppKit can ask the backing to repaint a region extending into the split below it.
        let pixels = try bitmap(width: 2, height: 2) {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                NSGraphicsContext.current?.cgContext.translateBy(x: 0, y: 1)
                backing.draw(backing.bounds.insetBy(dx: -1, dy: -1))
                theme.backgroundColor.setFill()
                NSRect(x: 1, y: 0, width: 1, height: 1).fill()
            }
        }
        let expected = try #require(pixels.colorAt(x: 1, y: 0))
        #expect(pixels.colorAt(x: 0, y: 0) == expected)
        #expect(pixels.colorAt(x: 0, y: 1)?.alphaComponent == 0)
        return backing
    }
}

@MainActor
func bitmap(width: Int, height: Int, draw: () -> Void) throws -> NSBitmapImageRep {
    let pixels = try #require(
        NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
    let context = try #require(NSGraphicsContext(bitmapImageRep: pixels))
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = context
    draw()
    return pixels
}
