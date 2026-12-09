import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalFileDropTests {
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
        #expect(drop.promises.count == 1)
        #expect(drop.paths == [directory.path])
    }

    @Test
    @MainActor
    func discardingPromisesSuppressesAlreadyQueuedDelivery() async throws {
        let promises = TerminalFilePromises()
        defer { promises.removeAll() }
        let discarded = ScreenshotPromiseFixture()
        let retained = ScreenshotPromiseFixture()
        var deliveries: [URL] = []

        try #require(
            promises.receive([discarded]) {
                deliveries.append($0)
                return true
            })
        let discardedFile = try #require(discarded.file)
        try #require(FileManager.default.fileExists(atPath: discardedFile.path))
        promises.removeAll()
        try #require(
            promises.receive([retained]) {
                deliveries.append($0)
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
        let declined = ScreenshotPromiseFixture(name: "Declined.png")
        let accepted = ScreenshotPromiseFixture()
        var deliveries: [URL] = []
        try #require(
            promises.receive([failed, declined, accepted]) { file in
                deliveries.append(file)
                guard file == accepted.file else { return false }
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
        #expect(deliveries.count == 2)
        #expect(Set(deliveries) == [declinedFile, acceptedFile])
        #expect((try? Data(contentsOf: acceptedFile)) == Data([2]))
    }
}

extension TerminalWindowTests {
    @Test
    func droppingAFilePastesIntoTheTargetPane() async throws {
        let app = AppFixture(fileDropShell)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let target = controller.terminal
        let other = try app.splitRight(in: controller)
        try await waitFor("both drop fixtures") {
            [target, other].allSatisfy { dropTranscript($0).contains("drop-ready") }
        }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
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
        try await waitFor("the child to receive the drop") {
            dropTranscript(target).contains("[drop-received]")
        }
        #expect(dropTranscript(target).contains("[drop-ok]"), "\(dropTranscript(target))")
        #expect(!dropTranscript(other).contains("screenshot.png"))
    }

    @Test
    func rejectsNonFileAndMoveOnlyDrops() throws {
        let app = AppFixture(fileDropShell)
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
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
        let app = AppFixture(promiseDropShell)
        defer { app.close() }
        let terminal = try #require(
            app.delegate.controllers.first?.terminal as? SystemAppearanceTerminalView)
        let file = try await receiveScreenshotAndWaitForCleanup(in: terminal)
        terminal.send(txt: "\r")
        try await waitFor("the child to read the accepted screenshot") {
            dropTranscript(terminal).contains("[promise-result:")
        }
        #expect(dropTranscript(terminal).contains("[promise-result:retained screenshot]"))
        terminal.send(txt: "\r")
        try await waitFor("the promised screenshot to be deleted after exit") {
            !FileManager.default.fileExists(atPath: file.path)
        }
    }

    private func receiveScreenshotAndWaitForCleanup(in terminal: SystemAppearanceTerminalView)
        async throws -> URL
    {
        try await waitFor("the screenshot drop fixture") {
            dropTranscript(terminal).contains("drop-ready")
        }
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
        try await waitFor("the drop to clean up its rejected file") {
            !FileManager.default.fileExists(atPath: discarded.path)
        }
        return try #require(promise.file)
    }

    @Test
    func closingTheSessionDiscardsAPendingPromisedScreenshot() async throws {
        let app = AppFixture(promiseDropShell)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let terminal = try #require(controller.terminal as? SystemAppearanceTerminalView)
        try await waitFor("the screenshot drop fixture") {
            dropTranscript(terminal).contains("drop-ready")
        }
        let promise = DeferredScreenshotPromiseFixture()
        try #require(terminal.receivePromisedFiles([promise]))
        let folder = try #require(promise.destination)

        controller.closeSession()
        controller.closeSession()
        try #require(FileManager.default.fileExists(atPath: folder.path))
        try promise.finishWriting()
        try await waitFor("the pending screenshot to be discarded and the child to exit") {
            !FileManager.default.fileExists(atPath: folder.path) && !terminal.process.running
        }
        #expect(!dropTranscript(terminal).contains("Screenshot.png"))
    }

    private var fileDropShell: ShellLaunchPlan {
        shellFixture(
            #"""
            printf 'drop-ready\n'
            IFS= read -r line || exit 1
            if [ "${line##*/}" = "It'\''s a screenshot.png'" ]; then printf '[drop-ok]\n'; fi
            printf '[drop-received]\n'
            IFS= read -r finish
            """#)
    }

    private func makeDroppedFile() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let file = folder.appending(path: "It's a screenshot.png")
        try Data().write(to: file)
        return file
    }

    private var promiseDropShell: ShellLaunchPlan {
        shellFixture(
            #"""
            printf 'drop-ready\n'
            IFS= read -r line || exit 1
            path=${line#\'}
            path=${path%\' }
            printf '[promise-result:%s]\n' "$(/bin/cat "$path" 2>/dev/null)"
            IFS= read -r finish
            """#)
    }

    private func dropTranscript(_ terminal: LocalProcessTerminalView) -> String {
        String(decoding: terminal.getBufferAsData(), as: UTF8.self)
    }

    private func waitForDropEcho(_ filename: String, in terminal: LocalProcessTerminalView)
        async throws
    {
        try await waitFor("the dropped path to be echoed") {
            dropTranscript(terminal).split(separator: "\n").joined().contains(filename)
        }
    }
}
