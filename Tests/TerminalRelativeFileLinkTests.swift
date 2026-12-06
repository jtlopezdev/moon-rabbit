import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func relativeFileClickOffersTheShellFolderWhenThereIsNoDirectoryReport() async throws {
        let fixture = try RelativeFileFixture()
        defer { fixture.remove() }
        let app = AppFixture(fixture.plan)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let terminal = controller.terminal
        try await waitFor("the local shell to print a detected relative file") {
            terminal.visibleRowsText(0..<1) == [fixture.displayedLink]
        }
        try clickRelativeLink(in: terminal, window: window)
        try await waitFor("the relative file dialog") { window.attachedSheet != nil }
        let sheet = try #require(window.attachedSheet)
        defer { if window.attachedSheet === sheet { window.endSheet(sheet) } }
        let content = try #require(sheet.contentView)
        #expect(linkAlertText(in: content).contains { $0.contains(fixture.file.path) })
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
        let button = try #require(linkAlertButton(approve ? "Open File" : "Cancel", in: content))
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
        let open = try #require(linkAlertButton("Open File", in: view))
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
        #expect(linkAlertText(in: view).contains("Relative file unavailable"))
        try #require(linkAlertButton("OK", in: view)).performClick(nil)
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
        try await waitFor("the relative file dialog") { window.attachedSheet != nil }
        return try #require(window.attachedSheet)
    }

    private func clickRelativeLink(in terminal: LocalProcessTerminalView, window: NSWindow) throws {
        let cell = try #require(terminal.cellDimension)
        let point = NSPoint(x: cell.width * 2.5, y: terminal.bounds.height - cell.height * 0.5)
        let location = terminal.convert(point, to: nil)
        let down = try linkClick(.leftMouseDown, at: location, in: window)
        let up = try linkClick(.leftMouseUp, at: location, in: window)
        terminal.mouseDown(with: down)
        terminal.mouseUp(with: up)
    }

    private func linkClick(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow)
        throws -> NSEvent
    {
        try #require(
            NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: .command, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                pressure: 0))
    }

    private func linkAlertText(in view: NSView) -> [String] {
        let own = (view as? NSTextField).map { [$0.stringValue] } ?? []
        return own + view.subviews.flatMap(linkAlertText)
    }

    func linkAlertButton(_ title: String, in view: NSView) -> NSButton? {
        if let button = view as? NSButton, button.title == title { return button }
        return view.subviews.lazy.compactMap { linkAlertButton(title, in: $0) }.first
    }
}

struct RelativeFileFixture {
    let directory: URL
    let file: URL
    let displayedLink: String

    init() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString, isDirectory: true)
        directory = folder.resolvingSymlinksInPath()
        file = directory.appendingPathComponent("\(UUID().uuidString).swift")
        displayedLink = "./\(file.lastPathComponent):12:4"
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("// local fixture\n".utf8).write(to: file)
    }

    var plan: ShellLaunchPlan {
        shellFixture(
            """
            printf '%s\\n' '\(displayedLink)'
            IFS= read -r line || exit
            if [ "$line" = change ]; then
                cd another-folder || exit
                printf 'folder-changed\\n'
                IFS= read -r line
            fi
            """
        )
        .startingIn(directory.path)
    }

    func prepareAnotherDirectory() throws {
        let other = directory.appendingPathComponent("another-folder", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try Data("// different fixture\n".utf8).write(
            to: other.appendingPathComponent(file.lastPathComponent))
    }

    func remove() { try? FileManager.default.removeItem(at: directory) }
}
