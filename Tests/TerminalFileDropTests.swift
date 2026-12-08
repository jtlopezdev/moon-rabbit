import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

struct TerminalFileDropTests {
    @Test
    func quotesAbsolutePathsInDropOrder() {
        let paths = ["/tmp/Screenshot 1.png", #"/tmp/It's $5 \! 📸.jpeg"#]
        #expect(
            TerminalFileDrop.pasteText(for: paths)
                == #"'/tmp/Screenshot 1.png' '/tmp/It'\''s $5 \! 📸.jpeg'"#)
        #expect(
            TerminalFileDrop.pasteText(for: ["/tmp/'\u{301}.png"]) == "'/tmp/'\\''\u{301}.png'")
        #expect(TerminalFileDrop.pasteText(for: ["/tmp/last'"]) == #"'/tmp/last'\'''"#)
    }

    @Test(arguments: [
        [], ["relative.png"], ["/tmp/ok.png", "/tmp/a\nb.png"], ["/tmp/a\u{1F}b.png"],
        ["/tmp/a\u{7F}b.png"],
    ])
    func rejectsEmptyDropsAndPathsTheTerminalCannotPasteVerbatim(paths: [String]) {
        #expect(TerminalFileDrop.pasteText(for: paths) == nil)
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

        try #require(promises.receive([discarded]) { deliveries.append($0) })
        let discardedFile = try #require(discarded.file)
        try #require(FileManager.default.fileExists(atPath: discardedFile.path))
        promises.removeAll()
        try #require(promises.receive([retained]) { deliveries.append($0) })
        let retainedFile = try #require(retained.file)

        try await waitFor("the discarded callback to finish and the current file to arrive") {
            !FileManager.default.fileExists(atPath: discardedFile.path)
                && deliveries.contains(retainedFile)
        }
        #expect(deliveries == [retainedFile])
        #expect(FileManager.default.fileExists(atPath: retainedFile.path))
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
        let promise = ScreenshotPromiseFixture()
        try await waitFor("the screenshot drop fixture") {
            dropTranscript(terminal).contains("drop-ready")
        }
        #expect(
            Set(terminal.registeredDraggedTypes).isSuperset(of: TerminalFilePromises.draggedTypes))
        try #require(terminal.receivePromisedFiles([promise]))
        let file = try #require(promise.file)
        try await waitForDropEcho("Screenshot.png", in: terminal)
        terminal.send(txt: "\r")
        try await waitFor("the child to receive the path") {
            dropTranscript(terminal).contains("[promise-ok]")
        }
        #expect(FileManager.default.fileExists(atPath: file.path))
        terminal.send(txt: "\r")
        try await waitFor("the promised screenshot to be deleted after exit") {
            !FileManager.default.fileExists(atPath: file.path)
        }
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
        let promise = ScreenshotPromiseFixture()
        try #require(terminal.receivePromisedFiles([promise]))
        let file = try #require(promise.file)

        controller.closeSession()
        controller.closeSession()
        try await waitFor("the pending screenshot to be discarded and the child to exit") {
            !FileManager.default.fileExists(atPath: file.path) && !terminal.process.running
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
            if [ "${line##*/}" = "Screenshot.png' " ]; then printf '[promise-ok]\n'; fi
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
