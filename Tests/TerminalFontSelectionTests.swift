import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func fontMenuDelegateDoesNotRewriteAnUnrelatedMenu() throws {
        let app = try HostedCommandWindow(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let fontMenu = try terminalFontMenu(in: app.root)
        let unrelated = NSMenu(title: "Unrelated")
        unrelated.addItem(withTitle: "Original", action: nil, keyEquivalent: "")
        unrelated.delegate = fontMenu.delegate
        try #require(unrelated.delegate?.menuNeedsUpdate?(unrelated) != nil)
        #expect(unrelated.items.map(\.title) == ["Original"])
    }

    @Test
    func changingTheTerminalFontKeepsBothSplitShellsAliveAndPreservesTheirZoom() async throws {
        let app = AppFixture(fontSelectionShell)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let original = controller.terminal
        try app.press("=", keyCode: 24, in: window)
        let split = try app.splitRight(in: controller)
        try await expectFontShellsReady([original, split])
        let pids = [original.process.shellPid, split.process.shellPid]
        try selectTerminalFont("Menlo", in: app)
        #expect(original.font.fontName == "Menlo-Regular" && split.font.fontName == "Menlo-Regular")
        #expect(original.font.pointSize == 14 && split.font.pointSize == 13)
        #expect([original.process.shellPid, split.process.shellPid] == pids)
        try app.press("=", keyCode: 24, in: window)
        #expect(split.font.fontName == "Menlo-Regular" && split.font.pointSize == 14)
        try expectSelectedTerminalFont("Menlo", in: app)
    }

    @Test
    func selectingAFontUpdatesBothRunningPTYGridsWithinTheSameWindow() async throws {
        let app = try HostedCommandWindow(fontSelectionShell)
        defer { app.close() }
        let window = app.window
        let original = app.controller.terminal
        try app.split(.right)
        let split = app.controller.terminal
        let frame = window.frame
        let terminals = [original, split]
        try await expectFontShellsReady(terminals)
        // These fonts have different cell widths at 30 points on standard and Retina displays.
        for terminal in terminals {
            terminal.font = terminal.font.withSize(30)
            try await expectChildGrid(terminal, marker: "before")
        }
        let grids = terminals.map(\.terminalDimensions)
        let menu = try terminalFontMenu(in: app.root)
        let item = try #require(menu.item(withTitle: "Menlo"))
        try app.prepared.menuItem(item, in: app.root, target: app.delegate.fontMenu).activate {
            terminals.allSatisfy { $0.font.fontName == "Menlo-Regular" }
        }
        #expect(window.frame == frame)
        #expect(original.terminalDimensions != grids[0])
        #expect(split.terminalDimensions != grids[1])
        for terminal in terminals { try await expectChildGrid(terminal, marker: "after") }
    }

    @Test
    func selectedFontPersistsThroughRelaunchAndAppliesToRestoredSplitsAndNewTabs() throws {
        let defaults = AppFixture.isolatedDefaults()
        do {
            let app = AppFixture(fontSelectionShell, defaults: defaults)
            defer { app.close() }
            try selectTerminalFont("Menlo", in: app)
        }
        try seedWorkspace(
            TerminalWorkspaceSnapshot(groups: [
                .init(
                    directories: [nil], selectedTab: 0,
                    splits: [0: .init(direction: .below, directory: nil, selectsSecondary: false)])
            ]),
            in: defaults)
        let reopened = AppFixture(fontSelectionShell, defaults: defaults)
        defer { reopened.close() }
        let tab = try #require(reopened.delegate.controllers.first)
        let window = try #require(tab.window)
        try #require(tab.paneViews.count == 2)
        try reopened.press("t", keyCode: 17, in: window)
        try #require(reopened.delegate.controllers.count == 2)
        expectAllTerminalFonts(in: reopened, named: "Menlo-Regular", count: 3)
        try selectTerminalFont("System Monospace", in: reopened)
        expectAllTerminalFonts(
            in: reopened, named: TerminalFontPreference.systemFont.fontName, count: 3)
        #expect(defaults.object(forKey: "terminalFontFamily") == nil)
    }

    @Test(arguments: ["Helvetica", "Moon Rabbit Unavailable Font"])
    func invalidSavedFontsFallbackAndCannotBeSelected(invalidFamily: String) throws {
        let defaults = AppFixture.isolatedDefaults()
        defaults.set(invalidFamily, forKey: "terminalFontFamily")
        let app = try HostedCommandWindow(fontSelectionShell, defaults: defaults)
        defer { app.close() }
        let expected = TerminalFontPreference.systemFont.fontName
        #expect(app.controller.terminal.font.fontName == expected)
        let menu = try terminalFontMenu(in: app.root)
        #expect(menu.items.filter { $0.state == .on }.map(\.title) == ["System Monospace"])
        #expect(menu.item(withTitle: invalidFamily) == nil)
        let item = try #require(menu.item(withTitle: "Menlo"))
        item.representedObject = TerminalFontChoice(family: invalidFamily)
        try app.prepared.menuItem(item, in: app.root, target: app.delegate.fontMenu).activate {
            defaults.string(forKey: "terminalFontFamily") == invalidFamily
                && app.controller.terminal.font.fontName == expected
        }
    }

    private func expectAllTerminalFonts(in app: AppFixture, named: String, count: Int) {
        let views = app.delegate.controllers.flatMap(\.paneViews)
        let terminals = views.compactMap { $0 as? LocalProcessTerminalView }
        #expect(terminals.map(\.font.fontName) == Array(repeating: named, count: count))
    }

    func selectTerminalFont(_ title: String, in app: AppFixture) throws {
        let menu = try terminalFontMenu(in: app)
        let item = try #require(menu.item(withTitle: title))
        menu.performActionForItem(at: menu.index(of: item))
    }

    private func expectSelectedTerminalFont(_ title: String, in app: AppFixture) throws {
        let menu = try terminalFontMenu(in: app)
        #expect(menu.items.filter { $0.state == .on }.map(\.title) == [title])
    }

    private func terminalFontMenu(in app: AppFixture) throws -> NSMenu {
        try terminalFontMenu(in: #require(app.application.mainMenu))
    }

    private func terminalFontMenu(in root: NSMenu) throws -> NSMenu {
        let view = try #require(root.item(withTitle: "View")?.submenu)
        let menu = try #require(view.item(withTitle: "Terminal Font")?.submenu)
        // AppKit asks the delegate for dynamic items before tracking the menu.
        let delegate = try #require(menu.delegate)
        try #require(delegate.menuNeedsUpdate?(menu) != nil)
        return menu
    }

    private func expectFontShellsReady(_ terminals: [LocalProcessTerminalView]) async throws {
        try await waitFor("the font fixture shells to start") {
            terminals.allSatisfy { terminal in
                String(decoding: terminal.getBufferAsData(), as: UTF8.self).contains(
                    "font-shell-ready")
            }
        }
    }

    private var fontSelectionShell: ShellLaunchPlan {
        shellFixture(
            #"printf 'font-shell-ready\n'; while IFS= read -r marker; do printf '%s:' "$marker"; /bin/stty size; done"#
        )
    }
}
