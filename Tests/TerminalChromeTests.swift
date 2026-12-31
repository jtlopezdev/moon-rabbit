@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
    func newTabStartsWithTheSystemAppearance(_ name: NSAppearance.Name) async throws {
        let appearance = try #require(NSAppearance(named: name))
        let previousAppearance = NSApplication.shared.appearance
        defer { NSApplication.shared.appearance = previousAppearance }
        NSApplication.shared.appearance = appearance
        let app = AppFixture(.prompt("'ready\\n'"))
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first?.window)
        let tab = try app.open(.newTab, in: first)
        #expect(appearanceMatches(appearance, in: tab))
        try await expectOutput("ready", in: tab.terminal.transcript)
        #expect(appearanceMatches(appearance, in: tab))
    }

    @Test
    func runningSessionFollowsSystemAppearanceChanges() async throws {
        let light = try #require(NSAppearance(named: .aqua))
        let dark = try #require(NSAppearance(named: .darkAqua))
        let (_, controller, window) = try HostedCommandWindow(appearanceFixture).openWindow()
        let pane = controller.terminal
        try await pane.expectVisibleLine("initial")
        let pid = pane.process.shellPid
        for (appearance, phase) in [(light, "initial"), (dark, "dark"), (light, "light")] {
            window.appearance = appearance
            try await eventually(appearanceMatches(appearance, in: controller))
            try pane.expectDefaultColors(at: 0, theme: .moonRabbit)
            pane.send(txt: phase + "\n")
            try await pane.expectVisibleLine("received-" + phase)
            #expect(pane.process.running)
            #expect(pane.process.shellPid == pid)
        }
    }

    @Test
    func terminalBackgroundChangesLeaveTheTitlebarBackedAndGridUnobscured() throws {
        let (_, controller, window) = try HostedCommandWindow(.waitingForInput).openWindow()
        #expect(window.styleMask.contains(.fullSizeContentView))
        #expect(window.toolbar == nil)
        #expect(window.titlebarSeparatorStyle == .none)
        try controller.expectBackedTitlebarAndUnobscuredGrid()
        let original = window.backgroundColor
        #expect(controller.backgroundMatches())
        controller.applyTheme(.mercuryMist)
        #expect(window.backgroundColor != original && controller.backgroundMatches())
        try controller.expectBackedTitlebarAndUnobscuredGrid(theme: .mercuryMist)
    }

    @Test
    func nativeTabsAppearBelowTheTitlebarAndResizeWithTheWindow() async throws {
        let (app, _, first) = try AppFixture(.waitingForInput).openWindow()
        #expect(first.tabGroup?.isTabBarVisible != true)
        try first.expectCenteredWindowTitle("tmp")
        let secondController = try app.open(.newTab, in: first)
        let second = try #require(secondController.window)
        try await waitFor("the native tab row to appear") {
            second.tabGroup?.isTabBarVisible == true && second.nativeTabRow() != nil
        }
        #expect(second.tab.title == "tmp")
        #expect(second.tab.toolTip == "/private/tmp")
        let initialWidth = try second.expectNativeTabRow()
        try secondController.expectBackedTitlebarAndUnobscuredGrid()
        second.setContentSize(NSSize(width: 340, height: 400))
        try await waitFor("the native tab row to resize with the window") {
            (second.nativeTabRow()?.view.frame.width ?? initialWidth) < initialWidth
        }
        _ = try second.expectNativeTabRow()
        try secondController.expectBackedTitlebarAndUnobscuredGrid()
        try await app.closeChromeTab(secondController)
        try await eventually(first.tabGroup?.isTabBarVisible != true)
        try first.expectTitlebarBackground(.moonRabbit)
    }

    @Test
    func nativeTabMembershipChangesWithoutResizingTheWindowWidth() async throws {
        let (app, _, first) = try AppFixture(.waitingForInput).openWindow()
        let standardStyle = first.styleMask.subtracting(.fullSizeContentView)
        let contentSize = NSWindow.contentRect(forFrameRect: first.frame, styleMask: standardStyle)
            .size
        #expect(contentSize == NSSize(width: 720, height: 450))
        let secondController = try app.open(.newTab, in: first)
        let second = try #require(secondController.window)
        let group = try #require(second.tabGroup)
        let windowWidth = second.frame.width
        let thirdController = try app.open(.newTab, in: second)
        let third = try #require(thirdController.window)
        try await eventually(group.windows.count == 3 && group.selectedWindow === third)
        #expect(third.tabGroup === group)
        #expect(third.frame.width == windowWidth)

        try await app.closeChromeTab(thirdController)
        try await eventually(group.windows.count == 2 && group.isTabBarVisible)
        #expect(group.selectedWindow?.frame.width == windowWidth)
    }
}

// Appearance reporting is unsupported. Its mode query must say so, and
// a system appearance change must not inject bytes before the next input.
private let appearanceFixture = shellFixture(
    #"""
    stty raw -echo || exit
    printf '\033[?2031h\033[?996n\033[?2031$p'
    reply=$(dd bs=1 count=11 2>/dev/null)
    [ "$reply" = "$(printf '\033[?2031;0$y')" ] || exit 1
    printf 'initial\r\n'
    while IFS= read -r line; do printf 'received-%s\r\n' "$line"; done
    """#)

extension TerminalWindowController {
    fileprivate func backgroundMatches() -> Bool {
        terminal.backgroundColor.usingColorSpace(.sRGB)
            == window?.backgroundColor.usingColorSpace(.sRGB)
    }

    fileprivate func expectBackedTitlebarAndUnobscuredGrid(theme: TerminalTheme = .moonRabbit)
        throws
    {
        let window = try #require(self.window)
        try window.expectTitlebarBackground(theme)
        let content = try #require(window.contentView)
        content.layoutSubtreeIfNeeded()
        let terminalFrame = terminal.convert(terminal.bounds, to: content)
        #expect(terminalFrame == content.safeAreaRect.insetBy(dx: 14, dy: 11))
        let grid = terminal.convert(terminal.bounds, to: nil)
        #expect(grid.maxY <= window.contentLayoutRect.maxY)
        #expect(terminalFrame.maxY < content.bounds.maxY)
    }
}

extension NSWindow {
    fileprivate func expectNativeTabRow() throws -> CGFloat {
        let accessory = try #require(nativeTabRow())
        #expect(accessory.view.window === self)
        let zoom = try #require(standardWindowButton(.zoomButton))
        let controls = zoom.convert(zoom.bounds, to: nil)
        let tabs = accessory.view.convert(accessory.view.bounds, to: nil)
        #expect(tabs.midY < controls.midY)
        try expectCenteredWindowTitle(title)
        return tabs.width
    }

    func expectCenteredWindowTitle(
        _ title: String, truncating lineBreakMode: NSLineBreakMode = .byTruncatingTail
    ) throws {
        contentView?.superview?.layoutSubtreeIfNeeded()
        let accessory = try #require(
            titlebarAccessoryViewControllers.first { $0.layoutAttribute == .top })
        let label = try #require(accessory.view.subviews.first as? NSTextField)
        #expect(titleVisibility == .hidden)
        #expect(label.window === self)
        #expect(!label.visibleRect.isEmpty)
        #expect(label.accessibilityValue() == title)
        #expect(label.textColor == NSColor.textColor)
        #expect(label.alignment == .center)
        #expect(label.lineBreakMode == lineBreakMode)
        let frame = label.convert(label.bounds, to: nil)
        #expect(abs(frame.midX - self.frame.width / 2) <= 0.5)
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            let control = try #require(standardWindowButton(button))
            #expect(!frame.intersects(control.convert(control.bounds, to: nil)))
        }
    }

    fileprivate func nativeTabRow() -> NSTitlebarAccessoryViewController? {
        titlebarAccessoryViewControllers.first { $0.layoutAttribute == .bottom }
    }
}

extension AppFixture {
    fileprivate func closeChromeTab(_ controller: TerminalWindowController) async throws {
        let window = try #require(controller.window)
        try await waitFor("the selected tab to have its shell in the foreground") {
            window.tabGroup?.selectedWindow === window
                && controller.activePane.session.foregroundActivity() == .shell
        }
        window.performClose(nil)
        try #require(delegate.pendingClosePrompt == nil)
    }
}
