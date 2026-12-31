// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKitTesting

@testable import MoonRabbit

extension TerminalWindowTests {
    func clickTerminalLink(in terminal: PrismTerminalView, window: NSWindow, at index: Int = 2)
        throws
    {
        let point = try linkPoint(in: terminal, at: index)
        terminal.mouseDown(with: try window.linkClick(.leftMouseDown, at: point))
        try #require(window.attachedSheet == nil && terminal.linkPress != nil)
        terminal.mouseUp(with: try window.linkClick(.leftMouseUp, at: point))
    }

    func linkPoint(in terminal: PrismTerminalView, at index: Int = 2) throws -> NSPoint {
        // An unrecognized press falls through to NSTextView's selection tracking loop.
        try #require(terminal.session.links.link(at: index) != nil)
        let layout = try #require(terminal.layoutManager)
        let container = try #require(terminal.textContainer)
        let glyph = layout.glyphIndexForCharacter(at: index)
        let rect = layout.boundingRect(
            forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        try #require(!rect.isEmpty)
        let point = NSPoint(
            x: terminal.textContainerOrigin.x + rect.midX,
            y: terminal.textContainerOrigin.y + rect.midY)
        try #require(terminal.visibleRect.contains(point))
        return terminal.convert(point, to: nil)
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
        file = directory.appendingPathComponent("fixture.txt")
        displayedLink = "./\(file.lastPathComponent)"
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

@MainActor
final class HostedFileLink {
    let terminal: PrismTerminalView
    private let owner: PreparedWindow
    private var pending: Result<PreparedWindow.AlertRequest, Error>?
    private(set) var opened = [URL]()

    init(_ fixture: RelativeFileFixture) async throws {
        let host = try HostedCommandWindow(fixture.plan).scoped()
        terminal = host.controller.terminal
        owner = host.prepared
        let session = terminal.session
        session.links = PrismLinks(session: session) { [weak self] alert, window, escape, reply in
            guard let self else { return }
            let label = alert.accessoryView as? TerminalTextLabel
            #expect(label?.stringValue == fixture.file.path)
            pending = Result {
                try owner.captureAlert(
                    alert, for: window, escapeResponse: escape, completion: reply)
            }
        }
        session.links.open = { [weak self] in self?.opened.append($0) }
        try await terminal.expectVisibleLine(fixture.displayedLink)
    }

    func request() throws -> PreparedWindow.AlertRequest {
        let links = terminal.session.links
        links.present(try #require(links.link(at: 2)), at: 2)
        defer { pending = nil }
        let result = try #require(pending)
        let request = try result.get()
        #expect(request.buttons.map(\.title) == ["Cancel", "Open File"])
        return request
    }
}

extension NSWindow {
    func linkClick(_ type: NSEvent.EventType, at point: NSPoint) throws -> NSEvent {
        try #require(
            NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: .command, timestamp: 0,
                windowNumber: windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                pressure: type == .leftMouseUp ? 0 : 1))
    }
}
