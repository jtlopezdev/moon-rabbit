// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalFileDropTests {
    @Test
    @MainActor
    func vanishedPromiseDoesNotBlockPartialCleanupOrReachThePaste() async throws {
        let promises = TerminalFilePromises()
        defer { promises.removeAll() }
        let vanished = ScreenshotPromiseFixture(name: "Gone.png")
        let failed = ScreenshotPromiseFixture(name: "Partial", failure: .init(.fileWriteUnknown))
        let last = DeferredScreenshotPromiseFixture()
        let items: [TerminalDropItem] = [.promise(vanished), .promise(failed), .promise(last)]
        var deliveries: [[URL]] = []
        let receiving = promises.receive(items) {
            deliveries.append($0)
            return true
        }
        try #require(receiving)
        let partial = try #require(failed.file)
        let valid = try #require(last.destination).appending(path: "Screenshot.png")
        await drainTerminalCallbacks()
        try FileManager.default.removeItem(at: #require(vanished.file))
        try last.finishWriting()
        try await waitFor("the surviving file") { !deliveries.isEmpty }
        #expect(deliveries == [[valid]])
        try await verifyDropCleanup(of: partial, retaining: [valid])
    }

    @Test
    @MainActor
    func unsafeFileNamesDoNotSuppressTheirNeighbors() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let first = URL(filePath: "/tmp/Leading.png")
        let rejected = URL(filePath: "/tmp/Line\nBreak.png")
        let last = URL(filePath: "/tmp/Trailing.png")
        try #require(board.writeObjects([first as NSURL, rejected as NSURL, last as NSURL]))
        let drop = TerminalDropItems(board)
        #expect(drop.immediateText == "'/tmp/Leading.png' '/tmp/Trailing.png'")
    }

    @Test
    @MainActor
    func failedPromiseLeavesExistingFilesAndNoStagingFolder() async throws {
        let promises = TerminalFilePromises()
        defer { promises.removeAll() }
        let failed = ScreenshotPromiseFixture(failure: .init(.fileWriteUnknown))
        let existing = try #require(Bundle.main.executableURL)
        var deliveries: [[URL]] = []
        let receiving = promises.receive([.promise(failed), .file(existing)]) {
            deliveries.append($0)
            return true
        }
        try #require(receiving)
        let folder = try #require(failed.file).deletingLastPathComponent()
        try #require(FileManager.default.fileExists(atPath: folder.path))
        try await verifyDropCleanup(of: folder, retaining: [existing])
        #expect(deliveries == [[existing]])
    }

    @Test
    @MainActor
    func filePromiseTakesPrecedenceOverTheSameItemsFileURL() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let delegate = FilePromiseProviderFixture()
        let provider = NSFilePromiseProvider(fileType: "public.png", delegate: delegate)
        let image = NSPasteboardItem()
        for type in provider.writableTypes(for: board) {
            if let value = provider.pasteboardPropertyList(forType: type) {
                try #require(image.setPropertyList(value, forType: type))
            }
        }
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        let fallback = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
        try #require(image.setString(fallback.absoluteString, forType: .fileURL))
        try #require(board.writeObjects([image, directory as NSURL]))
        let drop = TerminalDropItems(board)
        try #require(drop.items.count == 2)
        guard case .promise = drop.items[0], case .file(let url) = drop.items[1] else {
            Issue.record("Expected a promise followed by the directory")
            return
        }
        #expect(url.path == directory.path && drop.immediateText == nil)
    }

    @Test
    @MainActor
    func promisedFilesFollowDragOrderAcrossFailures() async throws {
        let promises = TerminalFilePromises()
        defer { promises.removeAll() }
        let drop = MixedDrop(existing: try #require(Bundle.main.executableURL))
        var deliveries: [[URL]] = []
        let receiving = promises.receive(drop.items) {
            deliveries.append($0)
            return true
        }
        try #require(receiving)
        let files = try await drop.resolveInReverseOrder {
            #expect(deliveries.isEmpty)
        }
        #expect(deliveries == [files])
    }
}

extension TerminalWindowTests {
    enum DropOrder: CaseIterable {
        case forward, reverse, interrupted
    }

    @Test(arguments: DropOrder.allCases)
    func promisedDropsRespectCompletionOrder(order: DropOrder) async throws {
        let (app, terminal, bytes) = try await inputReader()
        let sends = terminal.process.sendCount
        let first = DeferredScreenshotPromiseFixture()
        let second = DeferredScreenshotPromiseFixture()
        try #require(terminal.receivePromisedFiles([first]))
        try #require(terminal.receivePromisedFiles([second]))
        let (early, late) = order == .forward ? (first, second) : (second, first)
        let text = try finishScreenshot(early)
        try await verifyPastedBytes(text, at: bytes)
        #expect(terminal.process.sendCount == sends + 1)
        let folder = try #require(late.destination)
        if order == .interrupted { try app.type(.enter, in: terminal) }
        let suffix = try finishScreenshot(late)
        try await waitFor("the second completion to be pasted or discarded") {
            !FileManager.default.fileExists(atPath: folder.path)
                || (order != .interrupted && terminal.process.sendCount > sends + 1)
        }
        try #require(FileManager.default.fileExists(atPath: folder.path) == (order != .interrupted))
        try await verifyPastedBytes(text + (order == .interrupted ? Data([13]) : suffix), at: bytes)
        #expect(terminal.process.sendCount == sends + 2)
    }

    private func finishScreenshot(_ receiver: DeferredScreenshotPromiseFixture) throws -> Data {
        let file = try #require(receiver.destination).appending(path: "Screenshot.png")
        try receiver.finishWriting()
        let text = try #require(TerminalFileDrop.pasteText(for: [file.path]))
        return Data((text + " ").utf8)
    }

    @Test
    func mixedDropPastesOneOrderedBatch() async throws {
        let home = try temporaryHome()
        let existing = home.appending(path: "It's a screenshot.png")
        try Data([42]).write(to: existing)
        let (_, terminal, bytes) = try await inputReader(in: home)
        let sends = terminal.process.sendCount
        let drop = MixedDrop(existing: existing)
        try #require(terminal.receiveDrop(drop.items))
        let files = try await drop.resolveInReverseOrder {
            #expect(terminal.process.sendCount == sends)
            let pendingBytes = try Data(contentsOf: bytes)
            #expect(pendingBytes.isEmpty)
        }
        let text = try #require(TerminalFileDrop.pasteText(for: files.map(\.path)))
        try await verifyPastedBytes(Data((text + " ").utf8), at: bytes)
        #expect(terminal.process.sendCount == sends + 1)
    }
}

@MainActor
private struct MixedDrop {
    let existing: URL
    private let first = DeferredScreenshotPromiseFixture()
    private let failed = ScreenshotPromiseFixture(
        name: "Partial", failure: .init(.fileWriteUnknown))
    private let last = DeferredScreenshotPromiseFixture()

    init(existing: URL) {
        self.existing = existing
    }

    var items: [TerminalDropItem] {
        [.promise(first), .file(existing), .promise(failed), .file(existing), .promise(last)]
    }

    func resolveInReverseOrder(whilePending check: () throws -> Void) async throws -> [URL] {
        let partial = try #require(failed.file)
        try #require(FileManager.default.fileExists(atPath: partial.path))
        let lastFile = try completeDrop(last, name: "Last.png")
        await drainTerminalCallbacks()
        try check()
        let firstFile = try completeDrop(first, name: "First.png")
        let files = [firstFile, existing, existing, lastFile]
        try await verifyDropCleanup(of: partial, retaining: files)
        return files
    }

    private func completeDrop(_ receiver: DeferredScreenshotPromiseFixture, name: String) throws
        -> URL
    {
        let file = try #require(receiver.destination).appending(path: name)
        try receiver.finishWriting { _ in
            try Data([42]).write(to: file)
            return file
        }
        return file
    }
}

@MainActor
private func verifyDropCleanup(of partial: URL, retaining files: [URL]) async throws {
    try await eventually(!FileManager.default.fileExists(atPath: partial.path))
    await drainTerminalCallbacks()
    #expect(files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
}
