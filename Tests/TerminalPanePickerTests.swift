// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Carbon.HIToolbox

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func panePickerSelectsAnInactiveNativeTabAndItsExactPane() async throws {
        let (app, _, origin) = try AppFixture(ProgramBadgeFixture.shell).openWindow()
        let target = try openPickerTarget(in: app, from: origin)
        let tab = try #require(target.window)
        let left = target.terminal
        let right = try await app.activateAndSplitRight(in: target)
        target.simulateTerminalTitle("Deploy")
        try #require(tab.makeFirstResponder(left))
        try app.press(.newTab, in: tab)
        let group = try #require(tab.tabGroup)
        try #require(group.selectedWindow !== tab)

        let picker = try await PanePickerControls.open(in: app, from: origin)
        defer { picker.dismiss() }
        picker.enterQuery("deploy right pane")
        try #require(picker.table.numberOfRows == 1)
        let row = try picker.selectedText()
        #expect(["Deploy", "Right pane", "/private/tmp"].allSatisfy(row.contains))
        try picker.enter(in: app)
        #expect(group.selectedWindow === tab)
        #expect(target.terminal === right)
        try picker.expectDismissed(focusing: right, in: tab)
        try app.type(.x, .enter, in: right)
        try await ProgramBadgeFixture.awaitLine("x", in: right)
    }

    @Test
    func panePickerDoubleClickRestoresAMinimizedWindow() async throws {
        let (app, _, origin) = try AppFixture(ProgramBadgeFixture.shell).openWindow()
        let target = try openPickerTarget(in: app, from: origin)
        let window = try #require(target.window)
        target.simulateTerminalTitle("Review")
        window.performMiniaturize(nil)
        try await waitFor("the picker target to minimize") { window.isMiniaturized }

        let picker = try await PanePickerControls.open(in: app, from: origin)
        defer { picker.dismiss() }
        picker.enterQuery("review")
        try #require(picker.table.numberOfRows == 1)
        let action = try #require(picker.table.doubleAction)
        try #require(
            app.application.sendAction(action, to: picker.table.target, from: picker.table))
        try await waitFor("the exact minimized window and pane to be restored") {
            !window.isMiniaturized && window.firstResponder === target.terminalView
                && app.application.orderedWindows.first === window
        }
        try picker.expectDismissed(focusing: target.terminalView, in: window)
    }

    @Test
    func panePickerKeepsTheSamePaneSelectedAsAttentionChangesItsRow() async throws {
        let (app, controller, origin) = try AppFixture(ProgramBadgeFixture.shell).openWindow()
        controller.simulateTerminalTitle("Build")
        try app.press(.splitBelow, in: origin)
        let review = controller.terminal
        controller.simulateTerminalTitle("Review")

        let picker = try await PanePickerControls.open(in: app, from: origin)
        defer { picker.dismiss() }
        try #require(picker.table.numberOfRows == 2 && picker.table.selectedRow == 0)
        #expect(try picker.selectedText().contains("Top pane"))
        try picker.key("\u{f701}", code: kVK_DownArrow, in: app)
        #expect(picker.table.selectedRow == 1)
        review.send(txt: "blocked\n")
        try await eventually(picker.table.selectedRow == 0 && controller.needsInput)
        let selection = try picker.selectedText()
        #expect(["Review", "Bottom pane", "Needs Input"].allSatisfy(selection.contains))
        try picker.key("\u{f700}", code: kVK_UpArrow, in: app)
        #expect(picker.table.selectedRow == 0)
        try picker.enter(in: app)
        try picker.expectDismissed(focusing: review, in: origin)
    }

    @Test
    func panePickerRequiresANewSelectionWhenAFilteredPaneStopsNeedingInput() async throws {
        let (app, controller, origin, left, right) = try AppFixture(ProgramBadgeFixture.shell)
            .openSplit()
        left.send(txt: "blocked\n")
        right.send(txt: "blocked\n")
        try await waitFor("both requests") { controller.terminalPanes.allSatisfy(\.needsInput) }
        let picker = try await PanePickerControls.open(in: app, from: origin)
        defer { picker.dismiss() }
        picker.enterQuery("needs input")
        try #require(try picker.selectedText().contains("Left pane"))
        try await left.sendLine("working", until: picker.table.numberOfRows == 1)
        #expect(picker.table.selectedRow == -1)
        try picker.enter(in: app)
        #expect(picker.isVisible)
        try picker.key("\u{f701}", code: kVK_DownArrow, in: app)
        #expect(try picker.selectedText().contains("Right pane"))
        try picker.enter(in: app)
        try picker.expectDismissed(focusing: right, in: origin)
    }

    @Test
    func panePickerEmptySearchAndEscapeRestoreSecureKeyboardEntry() async throws {
        let fixture = try SecureKeyboardFixture()
        let app = fixture.app.scoped()
        let origin = fixture.window
        let controller = try #require(app.delegate.controllers.first)
        app.delegate.windowSelection = {
            TerminalWindowSelection(key: origin, main: origin, ordered: [])
        }
        fixture.toggle()

        let picker = try await PanePickerControls.open(in: app, from: origin)
        defer { picker.dismiss() }
        // The test host can deliver field-editor events without becoming the system key app.
        controller.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        #expect(fixture.calls == [.enable, .disable])
        picker.enterQuery("no pane matches this")
        #expect(picker.table.numberOfRows == 0 && picker.hasVisibleText("No matching panes"))
        try picker.key("\u{f701}", code: kVK_DownArrow, in: app)
        try picker.enter(in: app)
        #expect(picker.isVisible)
        try picker.key("\u{1b}", code: kVK_Escape, in: app)
        #expect(fixture.calls == [.enable, .disable, .enable])
        try picker.expectDismissed(focusing: fixture.terminal, in: origin)

        let reopened = try await PanePickerControls.open(in: app, from: origin)
        #expect(reopened.panel === picker.panel && reopened.search.stringValue.isEmpty)
        reopened.panel.performClose(nil)
        try reopened.expectDismissed(focusing: fixture.terminal, in: origin)
    }

    @Test
    func panePickerRejectsATargetWithADialogAndRechecksWhenItCloses() async throws {
        let (app, _, origin) = try AppFixture(ProgramBadgeFixture.shell).openWindow()
        let target = try openPickerTarget(in: app, from: origin)
        let window = try #require(target.window)
        target.simulateTerminalTitle("Review")
        let sheet = try blockInput(in: window)
        let picker = try await PanePickerControls.open(in: app, from: origin)
        defer { picker.dismiss() }
        picker.enterQuery("review")
        #expect(try picker.selectedText().contains("Dialog open"))
        try picker.enter(in: app)
        #expect(picker.isVisible && window.attachedSheet === sheet)
        let message = "Pane unavailable. Choose another pane."
        #expect(picker.hasVisibleText(message))
        window.endSheet(sheet)
        try await eventually((try? picker.selectedText().contains("Dialog open")) == false)
        #expect(!picker.hasVisibleText(message))
        try picker.enter(in: app)
        try picker.expectDismissed(focusing: target.terminalView, in: window)
    }

    private func openPickerTarget(in app: AppFixture, from window: NSWindow) throws
        -> TerminalWindowController
    {
        let target = try app.open(.newWindow, in: window)
        try #require(target.window !== window)
        return target
    }

    @Test
    func panePickerFindsTheExactPaneAcrossRestoredWindowsWithMatchingTabNames() async throws {
        let defaults = AppFixture.isolatedDefaults()
        try seedWorkspace(restoredReviewWorkspace, in: defaults)
        let app = AppFixture(workspaceShell, defaults: defaults).scoped()
        let controllers = app.delegate.controllers
        try #require(controllers.count == 3)
        let origin = try #require(controllers.first?.terminalWindow)
        let target = try #require(controllers[1].terminalWindow)
        let destination = try #require(controllers[1].paneViews.last)
        let group = try #require(target.tabGroup)
        try #require(group.selectedWindow !== target && target.firstResponder !== destination)
        try await pickRestoredReviewPane(from: origin, in: app)
        #expect(group.selectedWindow === target)
        #expect(target.firstResponder === destination)
        #expect(app.delegate.activeController === controllers[1])
    }

    private var restoredReviewWorkspace: TerminalWorkspaceSnapshot {
        TerminalWorkspaceSnapshot(groups: [
            .init(
                directories: ["/private/tmp"], selectedTab: 0, customTabTitles: [0: "Review"]),
            .init(
                directories: ["/private/var", "/private/tmp"], selectedTab: 1,
                customTabTitles: [0: "Review", 1: "Build"],
                splits: [
                    0: .init(
                        direction: .right, directory: "/private/etc",
                        selectsSecondary: false, dividerFraction: 0.6)
                ]),
        ])
    }

    private func pickRestoredReviewPane(from origin: NSWindow, in app: AppFixture) async throws {
        try app.press("P", keyCode: UInt16(kVK_ANSI_P), in: origin, modifiers: [.command, .shift])
        let picker = try #require(app.delegate.panePicker)
        defer { picker.dismiss() }
        let panel = try #require(picker.window)
        try await eventually(panel.firstResponder is NSTextView)
        let editor = try #require(panel.firstResponder as? NSTextView)
        editor.insertText(
            "Review /private/etc Right pane", replacementRange: NSRange(location: 0, length: 0))
        try app.type(.enter, in: editor)
        #expect(!picker.isOpen)
    }
}
