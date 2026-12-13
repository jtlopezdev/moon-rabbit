import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func relativeFileClickOffersTheShellFolderWhenThereIsNoDirectoryReport() async throws {
        let fixture = try RelativeFileFixture()
        defer { fixture.remove() }
        let app = confirmationOnly(fixture.plan)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let sheet = try await relativeFileSheet(for: fixture, in: controller)
        let content = try #require(sheet.contentView)
        let label = try #require(firstSubview(TerminalTextLabel.self, in: content))
        #expect(label.stringValue == fixture.file.path)
        #expect(label.visibleRect.contains(label.bounds))
        try expectFeedbackContrast(label)
        let size = NSSize(width: label.bounds.width, height: .greatestFiniteMagnitude)
        let cell = try #require(label.cell)
        #expect(
            cell.cellSize(forBounds: NSRect(origin: .zero, size: size)).height
                <= label.bounds.height)
    }

    @Test(arguments: [false, true])
    func longFilePathKeepsBothEndsAndCancelReachable(useEscape: Bool) async throws {
        let fixture = try RelativeFileFixture()
        defer { fixture.remove() }
        let folder = String(repeating: "W", count: 180)
        let parent = fixture.directory.appendingPathComponent(folder).appendingPathComponent(folder)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let file = parent.appendingPathComponent(fixture.file.lastPathComponent)
        try FileManager.default.copyItem(at: fixture.file, to: file)
        let app = confirmationOnly(fixture.plan.startingIn(parent.path))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let sheet = try await relativeFileSheet(for: fixture, in: controller)
        try await waitFor("the long destination to receive focus") {
            sheet.firstResponder is NSTextView
        }
        let content = try #require(sheet.contentView)
        try verifyLongPath(file.path, in: content, app: app)
        let cancel = try accessibleAlertButton("Cancel", in: content)
        #expect(sheet.defaultButtonCell?.controlView === cancel)
        try await cancelDestination(in: sheet, app: app, useEscape: useEscape)
        try await waitFor("Cancel to return to the terminal") {
            controller.window?.attachedSheet == nil
        }
        await drainTerminalCallbacks()
        #expect(controller.window?.firstResponder === controller.terminal)
    }

    private func cancelDestination(in sheet: NSWindow, app: AppFixture, useEscape: Bool)
        async throws
    {
        if useEscape {
            let parent = try #require(sheet.sheetParent)
            let tab = try app.keyEvent("\t", keyCode: UInt16(kVK_Tab), in: sheet, modifiers: [])
            app.application.sendEvent(tab)
            await drainTerminalCallbacks()
            try #require(parent.attachedSheet === sheet)
            try app.sendEscape(to: sheet)
        } else {
            let enter = try app.keyEvent(
                "\r", keyCode: UInt16(kVK_Return), in: sheet, modifiers: [])
            app.application.sendEvent(enter)
        }
    }

    private func confirmationOnly(_ plan: ShellLaunchPlan) -> AppFixture {
        AppFixture(plan) { frame in
            SwiftTermSession(
                frame: frame, openRelativeFile: { _, _ in Issue.record("Unexpected file open") })
        }
    }

    private func verifyLongPath(_ path: String, in content: NSView, app: AppFixture) throws {
        let text = try #require(firstSubview(NSTextView.self, in: content))
        #expect(!text.isEditable && text.isSelectable)
        #expect(text.accessibilityLabel() == "File path")
        #expect(text.accessibilityValue() == path)
        let scroll = try #require(text.enclosingScrollView)
        #expect(scroll.visibleRect.contains(scroll.bounds))
        let viewport = scroll.accessibilityFrame()
        let sheet = try #require(text.window)
        #expect(sheet.frame.contains(viewport))
        let glyphs = text.accessibilityFrame(for: NSRange(location: 0, length: path.utf16.count))
        #expect(!glyphs.isEmpty && glyphs.height > viewport.height)
        #expect(glyphs.minX >= viewport.minX - 1)
        #expect(glyphs.maxX <= viewport.maxX + 1)
        #expect(scroll.contentSize.height < text.bounds.height)
        #expect(text.visibleRect.minY == 0)
        let flags: NSEvent.ModifierFlags = [.command, .numericPad, .function]
        try app.type("\u{F701}", keyCode: UInt16(kVK_DownArrow), in: text, modifiers: flags)
        #expect(text.selectedRange() == NSRange(location: path.utf16.count, length: 0))
        #expect(text.visibleRect.minX == 0)
        #expect(text.visibleRect.maxY >= text.bounds.maxY - 1)
        try app.type("\u{F700}", keyCode: UInt16(kVK_UpArrow), in: text, modifiers: flags)
        #expect(text.visibleRect.minY == 0)
    }

    @Test(arguments: [true, false])
    func relativeFileConfirmationOpensOnlyTheDisplayedTarget(approve: Bool) async throws {
        let fixture = try RelativeFileFixture()
        defer { fixture.remove() }
        var opened: [URL] = []
        let app = AppFixture(fixture.plan) { frame in
            SwiftTermSession(frame: frame, openRelativeFile: { _, url in opened.append(url) })
        }
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        try await waitFor("the relative file to be visible") {
            controller.terminal.visibleRowsText(0..<1) == [fixture.displayedLink]
        }
        try clickRelativeLink(in: controller.terminal, window: window)
        let sheet = try #require(window.attachedSheet)
        defer { if window.attachedSheet === sheet { window.endSheet(sheet) } }
        let content = try #require(sheet.contentView)
        let button = try #require(alertButton(approve ? "Open File" : "Cancel", in: content))
        #expect(opened.isEmpty)
        button.performClick(nil)
        try await waitFor("the confirmation to close") { window.attachedSheet == nil }
        await drainTerminalCallbacks()
        #expect(opened == (approve ? [fixture.file] : []))
    }

    @Test(arguments: [true, false])
    func closingOrChangingDirectoryInvalidatesTheDisplayedFile(close: Bool) async throws {
        let fixture = try RelativeFileFixture()
        defer { fixture.remove() }
        try fixture.prepareAnotherDirectory()
        var opened: [URL] = []
        let app = AppFixture(fixture.plan) { frame in
            SwiftTermSession(frame: frame, openRelativeFile: { _, url in opened.append(url) })
        }
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let sheet = try await relativeFileSheet(for: fixture, in: controller)
        let view = try #require(sheet.contentView)
        let open = try #require(alertButton("Open File", in: view))
        if close {
            controller.closeSession()
        } else {
            controller.terminal.send(txt: "change\n")
            try await waitFor("the shell to change folders") {
                controller.terminal.visibleRowsText(0..<4).contains("folder-changed")
            }
            open.performClick(nil)
        }
        try await waitFor("the stale sheet to close") { controller.window?.attachedSheet == nil }
        await drainTerminalCallbacks()
        #expect(opened.isEmpty)
    }

    @Test
    func missingRelativeFileShowsAnUnavailableMessage() async throws {
        let fixture = try RelativeFileFixture()
        defer { fixture.remove() }
        try FileManager.default.removeItem(at: fixture.file)
        let app = AppFixture(fixture.plan)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let sheet = try await relativeFileSheet(for: fixture, in: controller)
        let view = try #require(sheet.contentView)
        #expect(textValues(in: view).contains("Relative file unavailable"))
        try #require(alertButton("OK", in: view)).performClick(nil)
    }

    @Test
    func relativeFileConfirmationClosesWhenItsShellExits() async throws {
        let fixture = try RelativeFileFixture()
        defer { fixture.remove() }
        var opened: [URL] = []
        let app = AppFixture(fixture.plan) { frame in
            SwiftTermSession(frame: frame, openRelativeFile: { _, url in opened.append(url) })
        }
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let sheet = try await relativeFileSheet(for: fixture, in: controller)
        let window = try #require(controller.window)
        defer { if window.attachedSheet === sheet { window.endSheet(sheet) } }

        controller.terminal.send(txt: "exit\n")
        try await waitFor("the exit to dismiss the relative file confirmation") {
            window.title == "Moon Rabbit — Shell exited" && window.attachedSheet == nil
        }
        await drainTerminalCallbacks()
        #expect(opened.isEmpty)
    }

    private func relativeFileSheet(
        for fixture: RelativeFileFixture, in controller: TerminalWindowController
    )
        async throws -> NSWindow
    {
        let window = try #require(controller.window)
        let terminal = controller.terminal
        try await waitFor("the relative file to be visible") {
            terminal.visibleRowsText(0..<1) == [fixture.displayedLink]
        }
        try clickRelativeLink(in: terminal, window: window)
        try await waitFor("the relative file dialog") { window.attachedSheet?.isVisible == true }
        return try #require(window.attachedSheet)
    }
}
