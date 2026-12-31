import SwiftTerm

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
        let controller = TerminalWindowController()
        let window = try #require(controller.window).scoped()
        window.appearance = light
        controller.open(appearanceFixture())
        try await expectOutput("initial:2", in: controller.terminal.transcript)
        let pid = controller.terminal.process.shellPid
        window.appearance = dark
        try await waitFor("the running session to switch to dark appearance") {
            appearanceMatches(dark, in: controller)
                && controller.terminal.transcript.contains("dark:1")
        }
        window.appearance = light
        try await waitFor("the running session to switch back to light appearance") {
            appearanceMatches(light, in: controller)
                && controller.terminal.transcript.contains("light:2")
        }
        #expect(controller.terminal.process.running)
        #expect(controller.terminal.process.shellPid == pid)
    }

    @Test
    func terminalBackgroundChangesLeaveTheTitlebarBackedAndGridUnobscured() async throws {
        let (controller, window) = try AppFixture(
            shellFixture(
                #"""
                printf 'ready\n'
                IFS= read -r line
                printf '\033]11;#2468AC\007'
                IFS= read -r line
                """#)
        ).scoped().firstWindow()
        #expect(window.styleMask.contains(.fullSizeContentView))
        #expect(window.toolbar == nil)
        #expect(window.titlebarSeparatorStyle == .none)
        try controller.expectBackedTitlebarAndUnobscuredGrid()
        let original = window.backgroundColor
        #expect(controller.backgroundMatches())
        try await expectOutput("ready", in: controller.terminal.transcript)
        controller.terminal.send(txt: "recolor\n")
        try await eventually(window.backgroundColor != original && controller.backgroundMatches())
        try controller.expectBackedTitlebarAndUnobscuredGrid()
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

    private func appearanceFixture() -> ShellLaunchPlan {
        shellFixture(
            #"""
            stty raw -echo || exit
            printf '\033[?2031h\033[?996n'
            for phase in initial dark light; do
                reply=$(dd bs=1 count=9 2>/dev/null | cut -c 8)
                printf '%s:%s\r\n' "$phase" "$reply"
            done
            IFS= read -r line
            """#)
    }
}

extension TerminalWindowController {
    fileprivate func backgroundMatches() -> Bool {
        guard let layerColor = terminal.layer?.backgroundColor else { return false }
        return NSColor(cgColor: layerColor)?.usingColorSpace(.sRGB)
            == window?.backgroundColor.usingColorSpace(.sRGB)
    }

    fileprivate func expectBackedTitlebarAndUnobscuredGrid() throws {
        let window = try #require(self.window)
        try window.expectTitlebarBackground(.moonRabbit)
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
