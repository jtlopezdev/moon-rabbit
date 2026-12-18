// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    enum PathSource: CaseIterable {
        case drop, picker
    }

    @Test(arguments: PathSource.allCases)
    func identicalPathsHaveDifferentEffectsOnPendingInput(source: PathSource) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let app = AppFixture(rawInputReader(in: home))
        defer { app.close() }
        let terminal = try await readyInputReader(in: app)
        let bytes = home.appending(path: "bytes")
        let promise = DeferredScreenshotPromiseFixture()
        try #require(terminal.receivePromisedFiles([promise]))
        let sends = terminal.process.sendCount

        let reply = try await verifyCursorReply(in: terminal, at: bytes)
        #expect(terminal.process.sendCount == sends + 1)
        try insertSamePath(source, in: terminal, app: app)
        #expect(terminal.sessionStatuses.first?.isAcknowledged == true)
        let prefix = reply + Data("'/bin/ls'".utf8)
        try await verifyPastedBytes(prefix, at: bytes)
        #expect(terminal.sessionStatuses.first?.isAcknowledged == true)
        try #require(terminal.process.sendCount == sends + 2)
        let expected = try await verifyPendingDrop(
            promise, after: source, in: terminal, prefix: prefix, at: bytes)

        // A silent reader could also leave the expected prefix untouched.
        try app.type("x", keyCode: 7, in: terminal)
        try await verifyPastedBytes(expected + Data("x".utf8), at: bytes)
        #expect(terminal.process.sendCount == sends + (source == .drop ? 4 : 3))
    }

    private func verifyCursorReply(in terminal: SystemAppearanceTerminalView, at bytes: URL)
        async throws -> Data
    {
        terminal.feed(text: "\u{1b}]7501;state=done\u{7}")
        try #require(terminal.sessionStatuses.first?.hasReadyResult == true)
        terminal.feed(text: "\u{1b}[3;5H\u{1b}[6n")
        let reply = Data("\u{1b}[3;5R".utf8)
        try await verifyPastedBytes(reply, at: bytes)
        #expect(terminal.sessionStatuses.first?.hasReadyResult == true)
        return reply
    }

    private func insertSamePath(
        _ source: PathSource, in terminal: SystemAppearanceTerminalView, app: AppFixture
    ) throws {
        let file = URL(filePath: "/bin/ls")
        switch source {
        case .drop:
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            try #require(board.writeObjects([file as NSURL]))
            try #require(terminal.performDragOperation(FileDropDraggingInfo(board)))
        case .picker:
            let window = try #require(terminal.window)
            let reply = try app.beginChoosingFiles(in: window)
            #expect(terminal.sessionStatuses.first?.hasReadyResult == true)
            reply([file])
        }
    }

    private func verifyPendingDrop(
        _ promise: DeferredScreenshotPromiseFixture, after source: PathSource,
        in terminal: SystemAppearanceTerminalView, prefix: Data, at bytes: URL
    ) async throws -> Data {
        let folder = try #require(promise.destination)
        let sends = terminal.process.sendCount
        try promise.finishWriting()
        try await waitFor("the promised drop to be delivered or discarded") {
            terminal.process.sendCount != sends
                || !FileManager.default.fileExists(atPath: folder.path)
        }
        let keep = source == .drop
        try #require(terminal.process.sendCount == sends + (keep ? 1 : 0))
        #expect(FileManager.default.fileExists(atPath: folder.path) == keep)
        let file = folder.appending(path: "Screenshot.png")
        #expect(FileManager.default.fileExists(atPath: file.path) == keep)
        let quoted = file.path.replacingOccurrences(of: "'", with: "'\\''")
        let expected = keep ? prefix + Data("'\(quoted)' ".utf8) : prefix
        try await verifyPastedBytes(expected, at: bytes)
        return expected
    }
}
