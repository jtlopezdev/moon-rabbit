// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func panePickerFindsTheExactPaneAcrossRestoredWindowsWithMatchingTabNames() async throws {
        let defaults = AppFixture.isolatedDefaults()
        try seedWorkspace(restoredReviewWorkspace, in: defaults)
        let app = AppFixture(workspaceShell, defaults: defaults)
        defer { app.close() }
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
        try await waitFor("the pane picker search field to gain focus") {
            panel.firstResponder is NSTextView
        }
        let editor = try #require(panel.firstResponder as? NSTextView)
        editor.insertText(
            "Review /private/etc Right pane", replacementRange: NSRange(location: 0, length: 0))
        try app.type("\r", keyCode: UInt16(kVK_Return), in: editor)
        #expect(!picker.isOpen)
    }
}
