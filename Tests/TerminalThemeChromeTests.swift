import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: TerminalTheme.allCases)
    func agentStatusesHaveDistinctShapesAndAccessibleNames(_ theme: TerminalTheme) throws {
        let needsInput = TerminalTabBadge(.program(.needsInput), theme: theme)
        let resultReady = TerminalTabBadge(.program(.resultReady), theme: theme)
        #expect(needsInput.accessibilityRole() == .image)
        #expect(resultReady.accessibilityRole() == .image)
        #expect(needsInput.accessibilityLabel() == "Needs Input")
        #expect(resultReady.accessibilityLabel() == "Result Ready")
        let inputImage = try #require(needsInput.image)
        let resultImage = try #require(resultReady.image)
        #expect(inputImage.accessibilityDescription == "Needs Input")
        #expect(resultImage.accessibilityDescription == "Result Ready")
        #expect(inputImage.isTemplate && resultImage.isTemplate)
        let inputShape = try #require(inputImage.tiffRepresentation)
        let resultShape = try #require(resultImage.tiffRepresentation)
        #expect(inputShape != resultShape)
    }

    @Test(arguments: [TerminalTabIndicator.needsInput, .resultReady])
    func tabChangesItsPixelArtInPlace(_ indicator: TerminalTabIndicator) throws {
        let controller = TerminalWindowController()
        let window = try #require(controller.window as? TerminalWindow)
        defer { window.close() }
        window.setTabBadge(.program(indicator))
        let badge = try #require(window.tab.accessoryView as? NSImageView)
        var images = Set<Data>()
        for theme in TerminalTheme.allCases {
            window.applyTheme(theme)
            window.setTabBadge(.program(indicator))
            #expect(window.tab.accessoryView === badge)
            let ink = indicator == .needsInput ? theme.attentionColor : theme.accentColor
            #expect(badge.contentTintColor?.usingColorSpace(.sRGB) == ink.usingColorSpace(.sRGB))
            let image = try #require(badge.image)
            #expect(image.size == NSSize(width: 14, height: 14))
            #expect(image.isTemplate)
            images.insert(try #require(image.tiffRepresentation))
        }
        #expect(images.count == TerminalTheme.allCases.count)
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
        window.backgroundColor = .blue
        session.latestProgramStatuses = [
            ProgramStatus(id: "", state: .blocked, isAcknowledged: false)
        ]
        session.onEvent?(.programStatusesChanged)
        let badge = try #require(window.tab.accessoryView)
        #expect(badge.accessibilityLabel() == "Needs Input")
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

    private func renderDivider(_ split: NSSplitView, in rect: NSRect) throws -> NSBitmapImageRep {
        try bitmap(width: Int(rect.width), height: Int(rect.height)) {
            NSGraphicsContext.current?.cgContext.translateBy(x: -rect.minX, y: -rect.minY)
            split.drawDivider(in: rect)
        }
    }
}
