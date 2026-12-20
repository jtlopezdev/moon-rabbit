// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func prismDeliversDropsOnlyToTheOriginalRecipient() async throws {
        let app = AppFixture(
            shellFixture("printf ready; IFS= read -r line; printf 'got<%s>' \"$line\""),
            makeSession: startupSession)
        defer { app.close() }
        let view = try #require(app.delegate.controllers.first?.prism)
        try await waitFor("the drop reader") { view.string.hasPrefix("ready") }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let info = FileDropDraggingInfo(board)
        let target = try #require(view.smokeSession.targets.snapshot())
        try checkFileDrag(info, in: view)
        try #require(view.smokeSession.targets.snapshot() === target)
        let pending = DeferredScreenshotPromiseFixture()
        try #require(view.receiveDrop([.promise(pending)], for: target))
        try #require(view.smokeSession.send([120]))
        let folder = try #require(pending.destination)
        try pending.finishWriting()
        try await waitFor("the revoked promise to be discarded") {
            !FileManager.default.fileExists(atPath: folder.path)
        }
        try #require(!view.receiveDrop([.promise(pending)], for: target))
        try #require(view.smokeSession.send([13]))
        try await waitFor("the child to check its input") {
            view.string.contains("got<'/bin/ls'x>")
        }
    }

    private func checkFileDrag(_ info: FileDropDraggingInfo, in view: PrismTerminalView) throws {
        #expect(!view.prepareForDragOperation(info))
        #expect(!view.performDragOperation(info))
        try #require(info.draggingPasteboard.writeObjects([URL(filePath: "/bin/ls") as NSURL]))
        info.draggingSourceOperationMask = .move
        #expect(view.draggingEntered(info).isEmpty)
        info.draggingSourceOperationMask = .copy
        #expect(view.draggingUpdated(info) == .copy)
        #expect(view.prepareForDragOperation(info))
        try #require(view.performDragOperation(info))
    }

    @Test
    func prismWaitsForPromisedFilesBeforePasting() async throws {
        let app = AppFixture(
            shellFixture("printf ready; IFS= read -r line; printf 'got<%s>' \"$line\""),
            makeSession: startupSession)
        defer { app.close() }
        let view = try #require(app.delegate.controllers.first?.prism)
        try await waitFor("the drop reader") { view.string.hasPrefix("ready") }
        let target = try #require(view.smokeSession.targets.snapshot())
        let fixture = ScreenshotPromiseFixture()
        try #require(
            view.receiveDrop([.promise(fixture), .file(URL(filePath: "/bin/ls"))], for: target))
        try await waitFor("both files in order") {
            view.smokeSession.machine.export().contains("Screenshot.png' '/bin/ls' ")
        }
        try #require(view.smokeSession.send([13]))
        try await waitFor("the full quoted input") {
            view.smokeSession.machine.export().contains("Screenshot.png' '/bin/ls' >")
        }
    }

    @Test
    func prismFileLinkChecksTheShownDestinationAgain() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "read.txt")
        try Data().write(to: file)
        let app = AppFixture(
            shellFixture("printf './read.txt\\n'; IFS= read -r line").startingIn(root.path),
            makeSession: startupSession)
        defer { app.close() }
        let view = try #require(app.delegate.controllers.first?.prism)
        try await waitFor("local file") { view.string.hasPrefix("./read.txt") }
        let window = try #require(view.window)
        var opened = [URL]()
        view.smokeSession.links.open = { opened.append($0) }
        try await clickFileLink(view, in: window)
        try await chooseFileButton("Open File", in: window)
        #expect(opened == [file.resolvingSymlinksInPath()])
        try await clickFileLink(view, in: window)
        try FileManager.default.removeItem(at: file)
        try await chooseFileButton("Open File", in: window)
        #expect(opened.count == 1)
        try await clickFileLink(view, in: window)
        try await chooseFileButton("OK", in: window)
    }

    private func clickFileLink(_ view: PrismTerminalView, in window: NSWindow) async throws {
        let event = try #require(
            NSEvent.mouseEvent(
                with: .leftMouseDown, location: view.convert(NSPoint(x: 25, y: 8), to: nil),
                modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
        view.mouseDown(with: event)
        try await waitFor("file confirmation") { window.attachedSheet != nil }
    }

    private func chooseFileButton(_ name: String, in window: NSWindow) async throws {
        let content = try #require(window.attachedSheet?.contentView)
        let button = try accessibleAlertButton(name, in: content)
        button.performClick(nil)
        try await waitFor("file sheet dismissal") { window.attachedSheet == nil }
        await drainTerminalCallbacks()
    }

    @Test
    func prismRechecksTheVisibleTokenBeforeOpening() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data().write(to: root.appending(path: "read.txt"))
        let app = AppFixture(
            shellFixture(repaintFileAsSuffix).startingIn(root.path), makeSession: startupSession)
        defer { app.close() }
        let view = try #require(app.delegate.controllers.first?.prism)
        try await waitFor("independent file") { view.string.hasPrefix("./read.txt") }
        let window = try #require(view.window)
        let session = view.smokeSession
        session.links.open = { _ in Issue.record("Opened a clipped path") }
        let target = try #require(session.targets.snapshot())
        try await clickFileLink(view, in: window)
        try Data().write(to: root.appending(path: "advance"))
        try await waitFor("same spelling with missing beginning") {
            session.machine.viewportClips.first?.start == true
                && view.string.hasPrefix("./read.txt")
        }
        #expect(session.targets.snapshot() === target)
        #expect(session.links.token(at: 3) == nil)
        try await chooseFileButton("Open File", in: window)
    }

    private var repaintFileAsSuffix: String {
        #"""
        printf './read.txt'
        while [ ! -f advance ]; do /bin/sleep 0.02; done
        set -- $(/bin/stty size)
        printf '\033[H\033[2K%*s./read.txt\033[H\033[M' "$2" x
        IFS= read -r line
        """#
    }

    @Test
    func prismRequiresConfirmationAndDismissesItWhenTheChildStops() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let part = String(repeating: "W", count: 180)
        let deep = root.appending(path: part).appending(path: part)
        try FileManager.default.createDirectory(at: deep, withIntermediateDirectories: true)
        try Data().write(to: deep.appending(path: "read.txt"))
        let app = AppFixture(
            shellFixture("printf './read.txt\\n'; IFS= read -r line").startingIn(deep.path),
            makeSession: startupSession)
        defer { app.close() }
        let view = try #require(app.delegate.controllers.first?.prism)
        try await waitFor("long path") { view.string.hasPrefix("./read.txt") }
        let window = try #require(view.window)
        view.smokeSession.links.open = { _ in Issue.record("Unexpected open") }
        try await clickFileLink(view, in: window)
        let content = try #require(window.attachedSheet?.contentView)
        let text = try #require(firstSubview(NSTextView.self, in: content))
        try #require(
            text.delegate?.textView?(text, doCommandBy: #selector(NSResponder.insertNewline(_:)))
                == true)
        try await waitFor("Return cancels") { window.attachedSheet == nil }
        try await clickFileLink(view, in: window)
        view.smokeSession.close()
        try await waitFor("close cancels") { window.attachedSheet == nil }
    }

    @Test
    func prismDoesNotOfferTheTailOfAURLAsALocalPath() {
        let suffix = "/guide.txt"
        let address = "https://example.org\n" + suffix
        #expect(PrismLinks.token(in: address, at: 23, joins: [false, true]) == nil)
        #expect(PrismLinks.token(in: address, at: 23, joins: [false, false]) == suffix)
        #expect(PrismLinks.token(in: suffix, at: 3, joins: [true]) == nil)
        #expect(PrismLinks.token(in: suffix, at: 3, joins: [false]) == suffix)
        #expect(
            PrismLinks.token(in: "./gui\nde.txt", at: 7, joins: [false, true]) == "./guide.txt")
    }

    @Test
    func prismRejectsOnlyTokensTouchingAClippedEdge() {
        let text = "界 ./ok /guide.txt\n/suffix ../other"
        let clips = [(start: false, end: true), (start: true, end: false)]
        for joins in [[false, false], [false, true]] {
            #expect(PrismLinks.token(in: text, at: 5, joins: joins, clips: clips) == "./ok")
            #expect(PrismLinks.token(in: text, at: 10, joins: joins, clips: clips) == nil)
            #expect(PrismLinks.token(in: text, at: 20, joins: joins, clips: clips) == nil)
            #expect(PrismLinks.token(in: text, at: 29, joins: joins, clips: clips) == "../other")
        }
        #expect(PrismLinks.token(in: "./guide.txt", at: 2, clips: [clips[0]]) == nil)
        #expect(PrismLinks.token(in: "./guide.txt", at: 2, clips: [clips[1]]) == nil)
    }

    @Test
    func prismDetectsOnlyExplicitVisiblePaths() {
        let text = "x ./path /tmp/a ../b"
        #expect(PrismLinks.token(in: text, at: 0) == nil)
        #expect(PrismLinks.token(in: text, at: 1) == nil)
        #expect(PrismLinks.token(in: text, at: 5) == "./path")
        #expect(PrismLinks.token(in: text, at: 12) == "/tmp/a")
        #expect(PrismLinks.token(in: text, at: 18) == "../b")
        #expect(PrismLinks.token(in: text, at: text.utf16.count) == nil)
    }
}
