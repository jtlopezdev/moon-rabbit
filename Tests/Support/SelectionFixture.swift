// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

@MainActor
struct SelectionFixture {
    let suite = UUID().uuidString
    let defaults: UserDefaults
    let activity: TerminalCopyActivity
    let app: AppFixture
    let board = NSPasteboard.withUniqueName()
    var edit: NSMenu { app.application.mainMenu?.item(withTitle: "Edit")?.submenu ?? NSMenu() }

    init(plan: ShellLaunchPlan? = nil) {
        let script = #"""
            /bin/stty raw -echo || exit 1
            printf 'private\r\nCafé 🐇\r\nretry later\r\nprivate'
            IFS= read -r reply && [ "$reply" = go ] || exit 2
            printf '\033[2J\033[Hdone\r\n'
            IFS= read -r citation && printf '%s' "$citation"
            IFS= read -r finish
            """#
        defaults = AppFixture.isolatedDefaults(suiteName: suite)
        activity = TerminalCopyActivity(defaults: defaults, pasteboard: board)
        let delegate = TerminalApplicationDelegate(
            launchPlan: plan ?? shellFixture(script), defaults: defaults
        ) { [activity] in startupSession($0, copyActivity: activity) }
        delegate.copyActivity = activity
        app = AppFixture(unlaunched: delegate)
        app.finishLaunching()
        let window = delegate.controllers.first?.window
        delegate.windowSelection = {
            TerminalWindowSelection(key: window, main: window, ordered: [window].compactMap { $0 })
        }
    }

    func ready(_ value: String = "Café 🐇\nretry later") async throws -> PrismSession {
        let controller = try #require(app.delegate.controllers.first)
        let session = try #require(controller.focusedCommandSession as? PrismSession)
        try await waitFor("selectable output") { session.terminal.string.contains(value) }
        session.terminal.setSelectedRange((session.terminal.string as NSString).range(of: value))
        return session
    }

    func perform(_ title: String) throws {
        let item = try #require(edit.item(withTitle: title))
        edit.update()
        try #require(item.isEnabled)
        edit.performActionForItem(at: edit.index(of: item))
    }

    func open(_ title: String) throws -> TerminalReadingWindow {
        let count = app.delegate.readers.windows.count
        try perform(title)
        try #require(app.delegate.readers.windows.count == count + 1)
        return try #require(app.delegate.readers.windows.last)
    }

    func shareAndResume() throws -> TerminalReadingWindow {
        let reader = try open("Share Selection…")
        try #require(reader.hostWindow.firstResponder === reader.textView)
        try app.type("\u{1b}", keyCode: 53, in: reader.textView)
        try #require(app.delegate.readingSource != nil)
        return reader
    }

    func close() {
        app.close()
        board.releaseGlobally()
        defaults.removePersistentDomain(forName: suite)
    }
}
