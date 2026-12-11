import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func panePickerSelectsAnInactiveNativeTabAndItsExactPane() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let origin = try #require(app.delegate.controllers.first?.window)
        let target = try openPickerTarget(in: app, from: origin)
        let tab = try #require(target.window)
        let left = target.terminal
        let right = try app.splitRight(in: target)
        target.simulateTerminalTitle("Deploy")
        try #require(tab.makeFirstResponder(left))
        try app.press("t", keyCode: UInt16(kVK_ANSI_T), in: tab)
        let group = try #require(tab.tabGroup)
        try #require(group.selectedWindow !== tab)

        let picker = try await PanePickerControls.open(in: app, from: origin)
        defer { picker.dismiss() }
        picker.enterQuery("deploy right pane")
        try #require(picker.table.numberOfRows == 1)
        let row = try picker.selectedText()
        #expect(["Deploy", "Right pane", "/private/tmp"].allSatisfy(row.contains))
        try picker.enter(in: app)
        #expect(!picker.isVisible && group.selectedWindow === tab)
        #expect(tab.firstResponder === right && target.terminal === right)
        try app.type("x", keyCode: UInt16(kVK_ANSI_X), in: right)
        try app.type("\r", keyCode: UInt16(kVK_Return), in: right)
        try await ProgramBadgeFixture.awaitLine("x", in: right)
    }

    @Test
    func panePickerDoubleClickRestoresAMinimizedWindow() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let origin = try #require(app.delegate.controllers.first?.window)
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
        #expect(!picker.isVisible)
    }

    @Test
    func panePickerKeepsTheSamePaneSelectedAsAttentionChangesItsRow() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let origin = try #require(controller.window)
        controller.simulateTerminalTitle("Build")
        try app.press("D", keyCode: UInt16(kVK_ANSI_D), in: origin, modifiers: [.command, .shift])
        let review = controller.terminal
        controller.simulateTerminalTitle("Review")

        let picker = try await PanePickerControls.open(in: app, from: origin)
        defer { picker.dismiss() }
        try #require(picker.table.numberOfRows == 2 && picker.table.selectedRow == 0)
        #expect(try picker.selectedText().contains("Top pane"))
        try picker.key("\u{f701}", code: kVK_DownArrow, in: app)
        #expect(picker.table.selectedRow == 1)
        review.send(txt: "blocked\n")
        try await waitFor("the selected pane to reorder after requesting input") {
            picker.table.selectedRow == 0 && controller.needsInput
        }
        let selection = try picker.selectedText()
        #expect(["Review", "Bottom pane", "Needs Input"].allSatisfy(selection.contains))
        try picker.key("\u{f700}", code: kVK_UpArrow, in: app)
        #expect(picker.table.selectedRow == 0)
        try picker.enter(in: app)
        #expect(!picker.isVisible && origin.firstResponder === review)
    }

    @Test
    func panePickerRequiresANewSelectionWhenAFilteredPaneStopsNeedingInput() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let origin = try #require(controller.window)
        let left = controller.terminal
        let right = try app.splitRight(in: controller)
        left.send(txt: "blocked\n")
        right.send(txt: "blocked\n")
        try await waitFor("both requests") { controller.terminalPanes.allSatisfy(\.needsInput) }
        let picker = try await PanePickerControls.open(in: app, from: origin)
        defer { picker.dismiss() }
        picker.enterQuery("needs input")
        try #require(try picker.selectedText().contains("Left pane"))
        left.send(txt: "working\n")
        try await waitFor("the cleared pane to leave the filtered list") {
            picker.table.numberOfRows == 1
        }
        #expect(picker.table.selectedRow == -1)
        try picker.enter(in: app)
        #expect(picker.isVisible)
        try picker.key("\u{f701}", code: kVK_DownArrow, in: app)
        #expect(try picker.selectedText().contains("Right pane"))
        try picker.enter(in: app)
        #expect(!picker.isVisible && origin.firstResponder === right)
    }

    @Test
    func panePickerEmptySearchAndEscapeRestoreSecureKeyboardEntry() async throws {
        let fixture = try SecureKeyboardFixture()
        let app = fixture.app
        defer { app.close() }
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
        #expect(!picker.isVisible && origin.firstResponder === fixture.terminal)
        #expect(fixture.calls == [.enable, .disable, .enable])

        let reopened = try await PanePickerControls.open(in: app, from: origin)
        #expect(reopened.panel === picker.panel && reopened.search.stringValue.isEmpty)
        reopened.panel.performClose(nil)
        #expect(!reopened.isVisible && origin.firstResponder === fixture.terminal)
    }

    @Test
    func panePickerRejectsATargetWithADialogAndRechecksWhenItCloses() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let origin = try #require(app.delegate.controllers.first?.window)
        let target = try openPickerTarget(in: app, from: origin)
        let window = try #require(target.window)
        target.simulateTerminalTitle("Review")
        let dialog = NSAlert()
        dialog.beginSheetModal(for: window, completionHandler: nil)
        let sheet = try #require(window.attachedSheet)
        defer { if window.attachedSheet === sheet { window.endSheet(sheet) } }
        let picker = try await PanePickerControls.open(in: app, from: origin)
        defer { picker.dismiss() }
        picker.enterQuery("review")
        #expect(try picker.selectedText().contains("Dialog open"))
        try picker.enter(in: app)
        #expect(picker.isVisible && window.attachedSheet === sheet)
        let message = "Pane unavailable. Choose another pane."
        #expect(picker.hasVisibleText(message))
        window.endSheet(sheet)
        try await waitFor("closing the dialog to remove the picker annotation") {
            (try? picker.selectedText().contains("Dialog open")) == false
        }
        #expect(!picker.hasVisibleText(message))
        try picker.enter(in: app)
        #expect(!picker.isVisible && window.firstResponder === target.terminalView)
    }

    private func openPickerTarget(in app: AppFixture, from window: NSWindow) throws
        -> TerminalWindowController
    {
        try app.press("n", keyCode: UInt16(kVK_ANSI_N), in: window)
        let target = try #require(app.delegate.controllers.last)
        try #require(target.window !== window)
        return target
    }
}

@MainActor
private struct PanePickerControls {
    let picker: TerminalPanePicker
    let panel: NSWindow
    let search: NSSearchField
    let table: NSTableView
    let editor: NSTextView

    var isVisible: Bool { picker.isOpen && panel.isVisible }

    static func open(in app: AppFixture, from origin: NSWindow) async throws -> Self {
        origin.makeKeyAndOrderFront(nil)
        try app.press("P", keyCode: UInt16(kVK_ANSI_P), in: origin, modifiers: [.command, .shift])
        let picker = try #require(app.delegate.panePicker)
        let panel = try #require(picker.window)
        try await waitFor("the pane search field to gain keyboard focus") {
            picker.isOpen && panel.isVisible && panel.firstResponder is NSTextView
        }
        let view = try #require(panel.contentView)
        let search = try #require(subview(NSSearchField.self, in: view))
        let table = try #require(subview(NSTableView.self, in: view))
        let editor = try #require(panel.firstResponder as? NSTextView)
        return Self(picker: picker, panel: panel, search: search, table: table, editor: editor)
    }

    func dismiss() { picker.dismiss() }

    func enterQuery(_ query: String) {
        editor.insertText(
            query, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
    }

    func enter(in app: AppFixture) throws { try key("\r", code: kVK_Return, in: app) }

    func key(_ value: String, code: Int, in app: AppFixture) throws {
        try app.type(value, keyCode: UInt16(code), in: editor)
    }

    func selectedText() throws -> [String] {
        try #require(table.selectedRow >= 0)
        let cell = try #require(
            table.view(atColumn: 0, row: table.selectedRow, makeIfNecessary: true))
        return textValues(in: cell)
    }

    func hasVisibleText(_ value: String) -> Bool {
        guard let content = panel.contentView else { return false }
        return visibleText(in: content).contains(value)
    }

    private func visibleText(in view: NSView) -> [String] {
        guard !view.isHidden else { return [] }
        let label = (view as? NSTextField)?.stringValue
        return [label].compactMap { $0 } + view.subviews.flatMap(visibleText)
    }

    private static func subview<View: NSView>(_ type: View.Type, in view: NSView) -> View? {
        if let candidate = view as? View { return candidate }
        return view.subviews.lazy.compactMap { Self.subview(type, in: $0) }.first
    }
}
