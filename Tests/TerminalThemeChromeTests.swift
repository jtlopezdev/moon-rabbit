import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @discardableResult
    func expectTitlebarBackground(_ theme: TerminalTheme, in window: NSWindow) throws -> NSView {
        #expect(window.titlebarAppearsTransparent)
        let content = try #require(window.contentView)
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
            window.effectiveAppearance.performAsCurrentDrawingAppearance {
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

    @Test(arguments: TerminalTheme.allCases)
    func tabBadgesRenderTheSameMarksInEveryTheme(_ theme: TerminalTheme) throws {
        let badge = TerminalTabBadge(.needsInput(source: nil), theme: theme)
        let host = try AppKitHost(badge, size: NSSize(width: 14, height: 14))
        defer { host.close() }
        let image = host.byRole(.image)
        #expect(try image.read().name == "Needs Input")
        try expectMark(badge, pixels: .needsInput, label: "Needs Input")

        badge.update(.resultReady, theme: theme)
        #expect(try image.read().name == "Result Ready")
        try expectMark(badge, pixels: .resultReady, label: "Result Ready")

        badge.update(.needsInput(source: nil), theme: theme)
        #expect(try image.read().name == "Needs Input")
        try expectMark(badge, pixels: .needsInput, label: "Needs Input")

        let result = TerminalTabBadge(.resultReady, theme: theme)
        try expectMark(result, pixels: .resultReady, label: "Result Ready")
    }

    func expectMark(
        _ badge: TerminalTabBadge, pixels: TerminalBadgePixels, label: String
    ) throws {
        try #require(pixels.rows.count == 14)
        let image = try #require(badge.image)
        #expect(image.isTemplate)
        #expect(image.size == NSSize(width: 14, height: 14))
        #expect(badge.toolTip == label)
        #expect(badge.accessibilityRole() == .image)
        #expect(badge.accessibilityLabel() == label)
        #expect(image.accessibilityDescription == label)
        for scale in [1, 2] {
            let side = 14 * scale
            let rendered = try bitmap(width: side, height: side) {
                NSGraphicsContext.current?.cgContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
                image.draw(in: NSRect(origin: .zero, size: image.size))
            }
            for y in 0..<side {
                let expected = pixels.rows[y / scale].flatMap {
                    Array(repeating: CGFloat($0 == "#" ? 1 : 0), count: scale)
                }
                let actual = (0..<side).compactMap { rendered.colorAt(x: $0, y: y)?.alphaComponent }
                try #require(actual == expected, "\(label) at \(scale)×, row \(y)")
            }
        }
    }

    @Test func splitEdgeFollowsTheFocusedPaneAndCurrentTheme() throws {
        let plan = ShellLaunchPlan.login(shell: "/bin/sh", homeDirectory: "/private/tmp")
        let app = AppFixture(plan, makeSession: CompositionSessions().make)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let left = controller.terminalView
        let split = try #require(left.superview?.superview as? NSSplitView)
        #expect(split.arrangedSubviews.count == 1)
        try app.press("d", keyCode: 2, in: window)
        let right = controller.terminalView
        try #require(right !== left && window.firstResponder === right)
        #expect(split.arrangedSubviews.count == 2)
        #expect(split.dividerThickness == 10)
        let moonEdge = try dividerColor(split, leading: false)
        try app.pressFocusPaneShortcut(in: window)
        try #require(window.firstResponder === left)
        #expect(try dividerColor(split, leading: true) == moonEdge)
        controller.applyTheme(.mercuryMist)
        #expect(try dividerColor(split, leading: true) != moonEdge)
        #expect(left.frame == left.superview?.bounds.insetBy(dx: 14, dy: 11))
        #expect(right.frame == right.superview?.bounds.insetBy(dx: 14, dy: 11))
        try expectNativeDividerWidth(split)
    }

    @Test
    func stackedSplitAccentFollowsKeyboardFocus() throws {
        let app = AppFixture(
            ShellLaunchPlan.login(shell: "/bin/sh", homeDirectory: "/private/tmp"),
            makeSession: CompositionSessions().make)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let split = try #require(controller.terminalView.superview?.superview as? NSSplitView)
        try app.press("D", keyCode: 2, in: window, modifiers: [.command, .shift])
        let top = try #require(split.arrangedSubviews.first)
        let height = split.dividerThickness
        let y = split.isFlipped ? top.frame.maxY : top.frame.minY - height
        let divider = NSRect(x: 0, y: y, width: 4, height: height)
        let topPixel = split.isFlipped ? Int(height) - 1 : 0
        let bottomPixel = Int(height) - 1 - topPixel

        let lower = try renderDivider(split, in: divider)
        #expect(lower.colorAt(x: 2, y: bottomPixel)?.alphaComponent == 1)
        #expect(lower.colorAt(x: 2, y: topPixel)?.alphaComponent == 0)
        try app.pressFocusPaneShortcut(in: window)
        let upper = try renderDivider(split, in: divider)
        #expect(upper.colorAt(x: 2, y: topPixel)?.alphaComponent == 1)
        #expect(upper.colorAt(x: 2, y: bottomPixel)?.alphaComponent == 0)
    }

    @Test
    func sessionEventsUpdateOnlyTheirNativeWindowPresentation() throws {
        let sessions = CompositionSessions()
        let plan = ShellLaunchPlan.login(shell: "/bin/sh", homeDirectory: "/private/tmp")
        let app = AppFixture(plan, makeSession: sessions.make)
        defer { app.close() }
        let window = try #require(app.delegate.controllers.first?.window as? TerminalWindow)
        let left = try #require(sessions.created.first)
        try app.press("d", keyCode: 2, in: window)
        try #require(sessions.created.count == 2)
        let right = try #require(sessions.created.last)
        try #require(window.firstResponder === right.view)
        let split = try #require(right.view.superview?.superview as? NSSplitView)
        right.changeBackground(to: .red)

        // Set window-owned presentation distinct from the active pane's current values.
        window.setFocusedPane(left.view)
        window.backgroundColor = .blue
        let divider = try dividerColor(split, leading: true)
        try expectRoutedSessionPresentation(in: window, from: right)
        #expect(try dividerColor(split, leading: true) == divider)
        #expect(window.firstResponder === right.view)
    }

    @Test
    func inactiveSplitPresentationAppearsWhenFocused() throws {
        let sessions = CompositionSessions()
        let plan = ShellLaunchPlan.login(shell: "/bin/sh", homeDirectory: "/private/tmp")
        let app = AppFixture(plan, makeSession: sessions.make)
        defer { app.close() }
        let window = try #require(app.delegate.controllers.first?.window)
        let left = try #require(sessions.created.first)
        try app.press("d", keyCode: 2, in: window)
        try #require(sessions.created.count == 2)
        let right = try #require(sessions.created.last)
        try #require(window.firstResponder === right.view)

        right.onEvent?(.titleChanged("Right logs"))
        right.changeBackground(to: .blue)
        left.onEvent?(.titleChanged("Left logs"))
        left.changeBackground(to: .red)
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
    ) throws {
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

    private func dividerColor(_ split: NSSplitView, leading: Bool) throws -> NSColor {
        let first = try #require(split.arrangedSubviews.first)
        let rect = NSRect(x: first.frame.maxX, y: 0, width: 10, height: 4)
        let pixels = try renderDivider(split, in: rect)
        for x in 0..<10 {
            let alpha = try #require(pixels.colorAt(x: x, y: 2)?.alphaComponent)
            #expect(alpha == ((leading ? x < 2 : x >= 8) ? 1 : 0))
        }
        return try #require(pixels.colorAt(x: leading ? 0 : 9, y: 2))
    }
}
