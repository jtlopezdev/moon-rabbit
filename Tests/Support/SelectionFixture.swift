// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

@MainActor
struct SelectionFixture {
    let suite = UUID().uuidString
    let defaults: UserDefaults
    let activity: TerminalCopyActivity
    let app: AppFixture
    let board = NSPasteboard.withUniqueName()
    let keyboard: SelectionKeyboard
    var edit: NSMenu { app.application.mainMenu?.item(withTitle: "Edit")?.submenu ?? NSMenu() }

    init(plan: ShellLaunchPlan? = nil, expectedQueuedKeys: Int = 0) {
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
        activity.isPaused = false
        let delegate = TerminalApplicationDelegate(
            launchPlan: plan ?? shellFixture(script), defaults: defaults
        ) { [activity] in startupSession($0, copyActivity: activity) }
        delegate.copyActivity = activity
        app = AppFixture(unlaunched: delegate)
        app.finishLaunching()
        let window = delegate.controllers.first?.window
        delegate.selectWindow(window)
        keyboard = SelectionKeyboard(in: window, expected: expectedQueuedKeys)
    }

    static let sample = "Café 🐇\nretry later"

    func ready(_ value: String = Self.sample) async throws -> PrismSession {
        let controller = try #require(app.delegate.controllers.first)
        let session = try #require(controller.focusedCommandSession as? PrismSession)
        try await waitFor("selectable output") { session.terminal.string.contains(value) }
        session.terminal.selectOccurrence(value)
        return session
    }

    func windowMenu() throws -> NSMenu {
        try #require(app.application.windowsMenu).updatedDraftMenu()
    }

    func insertionMenu() throws -> NSMenu {
        try #require(edit.item(withTitle: "Insert Shared Selection")?.submenu).updatedDraftMenu()
    }

    func chooseRecipient() throws {
        let menu = try windowMenu()
        let choice = try #require(menu.item(withTitle: "Use This Pane for Drafts"))
        try #require(choice.isEnabled && choice.state == .off)
        menu.performActionForItem(at: menu.index(of: choice))
    }

    func perform(_ title: String) throws {
        let item = try #require(edit.item(withTitle: title))
        edit.update()
        try #require(item.isEnabled)
        edit.performActionForItem(at: edit.index(of: item))
    }

    func open(_ title: String) throws -> TerminalReading {
        let count = app.delegate.readers.drafts.count
        try perform(title)
        try #require(app.delegate.readers.drafts.count == count + 1)
        return try #require(app.delegate.readers.drafts.last)
    }

    func shareAndResume() throws -> TerminalReading {
        let reader = try open("Share Selection…")
        try #require(reader.hostWindow?.firstResponder === reader.textView)
        try app.type(.escape, in: reader.textView)
        try #require(app.delegate.readingSource != nil)
        return reader
    }

    func close(sourceLocation: SourceLocation = #_sourceLocation) {
        keyboard.finish(sourceLocation: sourceLocation)
        app.close()
        board.releaseGlobally()
        defaults.removePersistentDomain(forName: suite)
    }
}

/// This fixture sends key downs to a specific window or menu. An extra key
/// down from the application queue must never reach a disposable terminal.
/// Report the count on the test task. An AppKit callback can run outside it.
@MainActor
final class SelectionKeyboard {
    private let expected: Int
    private var monitor: Any?
    private(set) var rejected = 0

    init(in window: NSWindow?, expected: Int) {
        self.expected = expected
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) {
            [weak self, weak window] event in
            guard let self, let window, (event.window ?? NSApp.keyWindow) === window else {
                return event
            }
            rejected += 1
            return nil
        }
    }

    func check(sourceLocation: SourceLocation = #_sourceLocation) throws {
        try #require(
            rejected <= expected, "Unexpected application key event. Check desktop isolation.",
            sourceLocation: sourceLocation)
    }

    func finish(sourceLocation: SourceLocation) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        #expect(
            rejected == expected, "Unexpected application key count. Check desktop isolation.",
            sourceLocation: sourceLocation)
    }
}

extension SelectionFixture {
    func select(
        _ text: String = Self.sample, sourceLocation: SourceLocation = #_sourceLocation
    ) async throws -> (SelectionFixture, PrismSession) {
        let session = try await scoped(sourceLocation: sourceLocation).ready(text)
        return (self, session)
    }

    func shareSelection(
        _ text: String = Self.sample, sourceLocation: SourceLocation = #_sourceLocation
    ) async throws
        -> (SelectionFixture, PrismSession, PrismTerminalView, TerminalReading, String)
    {
        let (_, session) = try await select(text, sourceLocation: sourceLocation)
        let reader = try shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id, sourceLocation: sourceLocation)
        return (self, session, session.terminal, reader, id)
    }

    func openQuestion(sourceLocation: SourceLocation = #_sourceLocation) throws
        -> (TerminalReading, TerminalSelectionSharing)
    {
        let reader = try open("Ask About Selection…")
        return (reader, try #require(reader.sharing, sourceLocation: sourceLocation))
    }
}

extension TerminalSelectionSharing {
    func promptView(at location: SourceLocation = #_sourceLocation) throws -> NSTextView {
        try #require(disclosure.scroll.documentView as? NSTextView, sourceLocation: location)
    }

    @discardableResult
    func editQuestion(_ text: String? = nil, sourceLocation: SourceLocation = #_sourceLocation)
        throws -> NSTextView
    {
        let editor = try #require(
            question.currentEditor() as? NSTextView, sourceLocation: sourceLocation)
        if let text { editor.insertText(text, replacementRange: editor.selectedRange()) }
        return editor
    }
}

extension TerminalReading {
    func click(
        _ title: String, checkingHost: Bool = false,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let button = try #require(alertButton(title, in: view), sourceLocation: sourceLocation)
        if checkingHost {
            try #require(
                button.window === hostWindow && button.isEnabled, sourceLocation: sourceLocation)
        }
        button.performClick(nil)
    }
}

extension NSTextView {
    @discardableResult
    func selectOccurrence(_ text: String) -> NSRange {
        let range = (string as NSString).range(of: text)
        setSelectedRange(range)
        return range
    }
}

@MainActor
extension NSMenu {
    func updatedDraftMenu() throws -> NSMenu {
        try #require(delegate?.menuNeedsUpdate?(self) != nil)
        update()
        return self
    }

    func chooseEnabled(_ title: String, at location: SourceLocation = #_sourceLocation) throws {
        let item = try #require(self.item(withTitle: title), sourceLocation: location)
        try #require(item.isEnabled, sourceLocation: location)
        performActionForItem(at: index(of: item))
    }
}

extension PrismSession {
    /// Advance the controlled shell and wait until it has printed the citation.
    func printCitation(_ text: String, until marker: String? = nil) async throws {
        try #require(send(Array("go\n\(text)\n".utf8)))
        try await expectOutput(marker ?? text, in: terminal.string)
    }
}
