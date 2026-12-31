import SwiftTerm

@testable import MoonRabbit

extension TerminalFileDropTests {
    @Test
    @MainActor
    func discardingPromisesSuppressesAlreadyQueuedDelivery() async throws {
        let promises = TerminalFilePromises()
        defer { promises.removeAll() }
        let discarded = ScreenshotPromiseFixture()
        let retained = ScreenshotPromiseFixture()
        var deliveries: [URL] = []

        try #require(
            promises.receive([.promise(discarded)]) {
                deliveries.append(contentsOf: $0)
                return true
            })
        let discardedFile = try #require(discarded.file)
        try #require(FileManager.default.fileExists(atPath: discardedFile.path))
        promises.removeAll()
        try #require(
            promises.receive([.promise(retained)]) {
                deliveries.append(contentsOf: $0)
                return true
            })
        let retainedFile = try #require(retained.file)

        try await waitFor("the discarded callback to finish and the current file to arrive") {
            !FileManager.default.fileExists(atPath: discardedFile.path)
                && deliveries.contains(retainedFile)
        }
        #expect(deliveries == [retainedFile])
        #expect(FileManager.default.fileExists(atPath: retainedFile.path))
    }

    @Test
    @MainActor
    func cleansPartialAndDeclinedFilesAlongsideAPastedFile() async throws {
        let promises = TerminalFilePromises()
        defer { promises.removeAll() }
        let failed = ScreenshotPromiseFixture(
            data: Data([1]), name: "Partial.png", failure: CocoaError(.fileWriteUnknown))
        let declined = ScreenshotPromiseFixture(name: "Declined\n.png")
        let accepted = ScreenshotPromiseFixture()
        var deliveries: [URL] = []
        try #require(
            promises.receive([.promise(failed), .promise(declined), .promise(accepted)]) { files in
                deliveries.append(contentsOf: files)
                guard let file = accepted.file, files == [file] else { return false }
                return (try? Data([2]).write(to: file, options: [.atomic])) != nil
            })
        let partialFile = try #require(failed.file)
        let declinedFile = try #require(declined.file)
        let acceptedFile = try #require(accepted.file)
        try #require(FileManager.default.fileExists(atPath: partialFile.path))

        try await waitFor("the partial and declined files to be removed") {
            !FileManager.default.fileExists(atPath: partialFile.path)
                && !FileManager.default.fileExists(atPath: declinedFile.path)
        }
        #expect(deliveries == [acceptedFile])
        #expect((try? Data(contentsOf: acceptedFile)) == Data([2]))
    }
}

extension TerminalWindowTests {
    @Test
    func droppingAFilePastesIntoTheTargetPane() async throws {
        let (app, controller) = try AppFixture(fileDropShell).openController()
        let target = controller.terminal
        let other = try app.splitRight(in: controller)
        try await eventually([target, other].allSatisfy { $0.transcript.contains("drop-ready") })
        let board = privatePasteboard()
        let file = try makeDroppedFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try #require(board.writeObjects([file as NSURL]))
        let drag = FileDropDraggingInfo(board)

        #expect(target.registeredDraggedTypes.contains(.fileURL))
        #expect(target.draggingEntered(drag) == .copy)
        #expect(target.performDragOperation(drag))
        #expect(controller.terminal === target)
        try await waitForDropEcho("screenshot.png", in: target)
        target.send(txt: "\r")
        try await expectOutput("[drop-received]", in: target.transcript)
        #expect(target.transcript.contains("[drop-ok]"), "\(target.transcript)")
        #expect(!other.transcript.contains("screenshot.png"))
    }

    @Test
    func rejectsNonFileAndMoveOnlyDrops() throws {
        let (_, terminal) = try AppFixture(fileDropShell).openTerminal()
        let board = privatePasteboard()
        let drag = FileDropDraggingInfo(board)
        try #require(board.writeObjects(["/tmp/not a file URL.png" as NSString]))
        #expect(terminal.draggingEntered(drag).isEmpty)
        #expect(!terminal.performDragOperation(drag))
        board.clearContents()
        try #require(board.writeObjects([FileManager.default.temporaryDirectory as NSURL]))
        drag.draggingSourceOperationMask = .move
        #expect(terminal.draggingUpdated(drag).isEmpty)
        #expect(!terminal.performDragOperation(drag))
    }

    @Test
    func promisedScreenshotStaysAvailableUntilTheChildExits() async throws {
        let app = AppFixture(promiseDropShell).scoped()
        let terminal = try #require(
            app.delegate.controllers.first?.terminal as? SystemAppearanceTerminalView)
        let file = try await receiveScreenshotAndWaitForCleanup(in: terminal)
        terminal.send(txt: "\r")
        try await expectOutput("[promise-result:", in: terminal.transcript)
        #expect(terminal.transcript.contains("[promise-result:retained screenshot]"))
        terminal.send(txt: "\r")
        try await eventually(!FileManager.default.fileExists(atPath: file.path))
    }

    private func receiveScreenshotAndWaitForCleanup(in terminal: SystemAppearanceTerminalView)
        async throws -> URL
    {
        try await expectOutput("drop-ready", in: terminal.transcript)
        #expect(
            Set(terminal.registeredDraggedTypes).isSuperset(of: TerminalFilePromises.draggedTypes))
        let caseSensitive = try FileManager.default.temporaryDirectory
            .resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
            .volumeSupportsCaseSensitiveNames
        let promise = ScreenshotPromiseFixture(
            data: Data("retained screenshot".utf8),
            name: caseSensitive == false ? "screenshot.png" : "Screenshot.png",
            reportedName: "Screenshot.png")
        let declined = ScreenshotPromiseFixture(name: "Declined\n.png")
        try #require(terminal.receivePromisedFiles([promise, declined]))
        let discarded = try #require(declined.file)
        try #require(FileManager.default.fileExists(atPath: discarded.path))
        try await eventually(!FileManager.default.fileExists(atPath: discarded.path))
        return try #require(promise.file)
    }

    @Test
    func closingTheSessionDiscardsAPendingPromisedScreenshot() async throws {
        let (_, controller) = try AppFixture(promiseDropShell).openController()
        let terminal = try #require(controller.terminal as? SystemAppearanceTerminalView)
        try await expectOutput("drop-ready", in: terminal.transcript)
        let promise = DeferredScreenshotPromiseFixture()
        weak var target: TerminalInputTarget?
        do {
            let original = try #require(terminal.inputTargets.snapshot())
            try #require(terminal.receivePromisedFiles([promise]))
            target = original
        }
        let folder = try #require(promise.destination)
        try #require(target != nil)

        controller.closeSession()
        #expect(target == nil)
        controller.closeSession()
        try #require(FileManager.default.fileExists(atPath: folder.path))
        try promise.finishWriting()
        try await waitFor("the pending screenshot to be discarded and the child to exit") {
            !FileManager.default.fileExists(atPath: folder.path) && !terminal.process.running
        }
        #expect(!terminal.transcript.contains("Screenshot.png"))
    }

    private func makeDroppedFile() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let file = folder.appending(path: "It's a screenshot.png")
        try Data().write(to: file)
        return file
    }

    private func waitForDropEcho(_ filename: String, in terminal: LocalProcessTerminalView)
        async throws
    {
        try await eventually(terminal.transcript.split(separator: "\n").joined().contains(filename))
    }
}

private let fileDropShell = shellFixture(
    #"""
    printf 'drop-ready\n'
    IFS= read -r line || exit 1
    if [ "${line##*/}" = "It'\''s a screenshot.png'" ]; then printf '[drop-ok]\n'; fi
    printf '[drop-received]\n'
    IFS= read -r finish
    """#)

private let promiseDropShell = shellFixture(
    #"""
    printf 'drop-ready\n'
    IFS= read -r line || exit 1
    path=${line#\'}
    path=${path%\' }
    printf '[promise-result:%s]\n' "$(/bin/cat "$path" 2>/dev/null)"
    IFS= read -r finish
    """#)
