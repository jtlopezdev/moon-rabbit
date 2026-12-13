// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    func clickRelativeLink(in terminal: LocalProcessTerminalView, window: NSWindow) throws {
        let point = try relativeLinkPoint(in: terminal)
        terminal.mouseDown(with: try linkClick(.leftMouseDown, at: point, in: window))
        try #require(window.attachedSheet == nil)
        terminal.mouseUp(with: try linkClick(.leftMouseUp, at: point, in: window))
    }

    func relativeLinkPoint(in terminal: LocalProcessTerminalView, row: Int = 0) throws -> NSPoint {
        let cell = try #require(terminal.cellDimension)
        let point = NSPoint(
            x: cell.width * 2.5,
            y: terminal.bounds.height - cell.height * (CGFloat(row) + 0.5))
        try #require(terminal.visibleRect.contains(point))
        return terminal.convert(point, to: nil)
    }

    func linkClick(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow)
        throws -> NSEvent
    {
        try #require(
            NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: .command, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                pressure: type == .leftMouseUp ? 0 : 1))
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
