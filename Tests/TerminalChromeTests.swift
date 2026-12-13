import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
    func newTabStartsWithTheSystemAppearance(_ name: NSAppearance.Name) async throws {
        let appearance = try #require(NSAppearance(named: name))
        let previousAppearance = NSApplication.shared.appearance
        defer { NSApplication.shared.appearance = previousAppearance }
        NSApplication.shared.appearance = appearance
        let app = AppFixture(shellFixture("printf 'ready\\n'; IFS= read -r line"))
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first?.window)
        let tab = try openChromeTab(from: first, in: app)
        #expect(appearanceMatches(appearance, in: tab))
        try await waitFor("the new tab's shell output") { hasOutput("ready", in: tab) }
        #expect(appearanceMatches(appearance, in: tab))
    }

    @Test
    func runningSessionFollowsSystemAppearanceChanges() async throws {
        let light = try #require(NSAppearance(named: .aqua))
        let dark = try #require(NSAppearance(named: .darkAqua))
        let controller = TerminalWindowController()
        let window = try #require(controller.window)
        defer { window.close() }
        window.appearance = light
        controller.open(appearanceFixture())
        try await waitFor("the shell to query and subscribe to the appearance") {
            hasOutput("initial:2", in: controller)
        }
        let pid = controller.terminal.process.shellPid
        window.appearance = dark
        try await waitFor("the running session to switch to dark appearance") {
            appearanceMatches(dark, in: controller) && hasOutput("dark:1", in: controller)
        }
        window.appearance = light
        try await waitFor("the running session to switch back to light appearance") {
            appearanceMatches(light, in: controller) && hasOutput("light:2", in: controller)
        }
        #expect(controller.terminal.process.running)
        #expect(controller.terminal.process.shellPid == pid)
    }

    @Test
    func terminalBackgroundChangesLeaveTheTitlebarBackedAndGridUnobscured() async throws {
        let app = AppFixture(
            shellFixture(
                #"""
                printf 'ready\n'
                IFS= read -r line
                printf '\033]11;#2468AC\007'
                IFS= read -r line
                """#))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        #expect(window.styleMask.contains(.fullSizeContentView))
        #expect(window.toolbar == nil)
        #expect(window.titlebarSeparatorStyle == .none)
        try expectBackedTitlebarAndUnobscuredGrid(controller)
        let original = window.backgroundColor
        #expect(backgroundMatches(controller))
        try await waitFor("chrome fixture shell prompt") {
            hasOutput("ready", in: controller)
        }
        controller.terminal.send(txt: "recolor\n")
        try await waitFor("chrome following the new terminal background") {
            window.backgroundColor != original && backgroundMatches(controller)
        }
        try expectBackedTitlebarAndUnobscuredGrid(controller)
    }

    @Test
    func nativeTabsAppearBelowTheTitlebarAndResizeWithTheWindow() async throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first?.window)
        #expect(first.tabGroup?.isTabBarVisible != true)
        try expectCenteredWindowTitle("tmp", in: first)
        let secondController = try openChromeTab(from: first, in: app)
        let second = try #require(secondController.window)
        try await waitFor("the native tab row to appear") {
            second.tabGroup?.isTabBarVisible == true && nativeTabRow(in: second) != nil
        }
        #expect(second.tab.title == "tmp")
        #expect(second.tab.toolTip == "/private/tmp")
        let initialWidth = try expectNativeTabRow(in: second)
        try expectBackedTitlebarAndUnobscuredGrid(secondController)
        second.setContentSize(NSSize(width: 340, height: 400))
        try await waitFor("the native tab row to resize with the window") {
            (nativeTabRow(in: second)?.view.frame.width ?? initialWidth) < initialWidth
        }
        _ = try expectNativeTabRow(in: second)
        try expectBackedTitlebarAndUnobscuredGrid(secondController)
        try await closeChromeTab(secondController, in: app)
        try await waitFor("the native tab row to close with the second tab") {
            first.tabGroup?.isTabBarVisible != true
        }
        try expectTitlebarBackground(.moonRabbit, in: first)
    }

    @Test
    func nativeTabMembershipChangesWithoutResizingTheWindowWidth() async throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first?.window)
        let standardStyle = first.styleMask.subtracting(.fullSizeContentView)
        let contentSize = NSWindow.contentRect(forFrameRect: first.frame, styleMask: standardStyle)
            .size
        #expect(contentSize == NSSize(width: 720, height: 450))
        let secondController = try openChromeTab(from: first, in: app)
        let second = try #require(secondController.window)
        let group = try #require(second.tabGroup)
        let windowWidth = second.frame.width
        let thirdController = try openChromeTab(from: second, in: app)
        let third = try #require(thirdController.window)
        try await waitFor("the third tab to join the group") {
            group.windows.count == 3 && group.selectedWindow === third
        }
        #expect(third.tabGroup === group)
        #expect(third.frame.width == windowWidth)

        try await closeChromeTab(thirdController, in: app)
        try await waitFor("two native tabs to remain after closing the third") {
            group.windows.count == 2 && group.isTabBarVisible
        }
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

    private func hasOutput(_ value: String, in controller: TerminalWindowController) -> Bool {
        String(decoding: controller.terminal.getBufferAsData(), as: UTF8.self).contains(value)
    }

    private func backgroundMatches(_ controller: TerminalWindowController) -> Bool {
        guard let layerColor = controller.terminal.layer?.backgroundColor else { return false }
        return NSColor(cgColor: layerColor)?.usingColorSpace(.sRGB)
            == controller.window?.backgroundColor.usingColorSpace(.sRGB)
    }

    private func expectBackedTitlebarAndUnobscuredGrid(_ controller: TerminalWindowController)
        throws
    {
        let window = try #require(controller.window)
        try expectTitlebarBackground(.moonRabbit, in: window)
        let content = try #require(window.contentView)
        content.layoutSubtreeIfNeeded()
        let terminalFrame = controller.terminal.convert(controller.terminal.bounds, to: content)
        #expect(terminalFrame == content.safeAreaRect.insetBy(dx: 14, dy: 11))
        let grid = controller.terminal.convert(controller.terminal.bounds, to: nil)
        #expect(grid.maxY <= window.contentLayoutRect.maxY)
        #expect(terminalFrame.maxY < content.bounds.maxY)
    }

    private func expectNativeTabRow(in window: NSWindow) throws -> CGFloat {
        let accessory = try #require(nativeTabRow(in: window))
        #expect(accessory.view.window === window)
        let zoom = try #require(window.standardWindowButton(.zoomButton))
        let controls = zoom.convert(zoom.bounds, to: nil)
        let tabs = accessory.view.convert(accessory.view.bounds, to: nil)
        #expect(tabs.midY < controls.midY)
        try expectCenteredWindowTitle(window.title, in: window)
        return tabs.width
    }

    func expectCenteredWindowTitle(
        _ title: String, in window: NSWindow,
        truncating lineBreakMode: NSLineBreakMode = .byTruncatingTail
    ) throws {
        window.contentView?.superview?.layoutSubtreeIfNeeded()
        let accessory = try #require(
            window.titlebarAccessoryViewControllers.first { $0.layoutAttribute == .top })
        let label = try #require(accessory.view.subviews.first as? NSTextField)
        #expect(window.titleVisibility == .hidden)
        #expect(label.window === window)
        #expect(!label.visibleRect.isEmpty)
        #expect(label.accessibilityValue() == title)
        #expect(label.textColor == NSColor.textColor)
        #expect(label.alignment == .center)
        #expect(label.lineBreakMode == lineBreakMode)
        let frame = label.convert(label.bounds, to: nil)
        #expect(abs(frame.midX - window.frame.width / 2) <= 0.5)
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            let control = try #require(window.standardWindowButton(button))
            #expect(!frame.intersects(control.convert(control.bounds, to: nil)))
        }
    }

    private func openChromeTab(from window: NSWindow, in app: AppFixture) throws
        -> TerminalWindowController
    {
        let previousCount = app.delegate.controllers.count
        try app.press("t", keyCode: 17, in: window)
        try #require(app.delegate.controllers.count == previousCount + 1)
        return try #require(app.delegate.controllers.last)
    }

    private func closeChromeTab(_ controller: TerminalWindowController, in app: AppFixture)
        async throws
    {
        let window = try #require(controller.window)
        try await waitFor("the selected tab to have its shell in the foreground") {
            window.tabGroup?.selectedWindow === window
                && controller.activePane.session.foregroundActivity() == .shell
        }
        window.performClose(nil)
        try #require(app.delegate.pendingClosePrompt == nil)
    }

    private func nativeTabRow(in window: NSWindow) -> NSTitlebarAccessoryViewController? {
        window.titlebarAccessoryViewControllers.first { $0.layoutAttribute == .bottom }
    }
}
