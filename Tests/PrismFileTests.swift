// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func prismDropsDiscardRevokedPromisesAndPasteTheNextBatchInOrder() async throws {
        let app = try HostedCommandWindow(
            shellFixture(
                "printf ready; while IFS= read -r line; do printf 'got<%s>\\n' \"$line\"; done"),
            makeSession: startupSession
        ).scoped()
        let view = app.controller.prism
        try await waitFor("the drop reader") { view.string.hasPrefix("ready") }
        try await view.checkRevokedDrop()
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
        try await withFileLink { view, window, file in
            var opened = [URL]()
            view.smokeSession.links.open = { opened.append($0) }
            try await view.clickFileLink(in: window)
            try await chooseFileButton("Open File", in: window)
            #expect(opened == [file.resolvingSymlinksInPath()])
            try await view.clickFileLink(in: window)
            try FileManager.default.removeItem(at: file)
            try await chooseFileButton("Open File", in: window)
            #expect(opened.count == 1)
            try await view.clickFileLink(in: window)
            try await chooseFileButton("OK", in: window)
        }
    }

    @Test
    func prismFileConsentDoesNotFollowARedirectedPath() async throws {
        try await withFileLink { view, window, file in
            var opened = [URL]()
            view.smokeSession.links.open = { opened.append($0) }
            try await view.clickFileLink(in: window)
            let other = file.deletingLastPathComponent().appending(path: "other.txt")
            let manager = FileManager.default
            try Data().write(to: other)
            try manager.removeItem(at: file)
            try manager.createSymbolicLink(at: file, withDestinationURL: other)
            try await chooseFileButton("Open File", in: window)
            #expect(opened.isEmpty)
            try await view.clickFileLink(in: window)
            try await chooseFileButton("Open File", in: window)
            #expect(opened == [other.resolvingSymlinksInPath()])
        }
    }

    private func withFileLink(
        script: String = "printf './read.txt\\n'; IFS= read -r line", longPath: Bool = false,
        check: @MainActor (PrismTerminalView, NSWindow, URL) async throws -> Void
    ) async throws {
        let root = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: root) }
        let part = String(repeating: "W", count: 180)
        let folder = longPath ? root.appending(path: part).appending(path: part) : root
        if longPath {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let file = folder.appending(path: "read.txt")
        try Data().write(to: file)
        let app = AppFixture(
            shellFixture(script).startingIn(folder.path), makeSession: startupSession)
        defer { app.close() }
        let view = try #require(app.delegate.controllers.first?.prism)
        try await waitFor("local file") { view.string.hasPrefix("./read.txt") }
        try await check(view, try #require(view.window), file)
    }

    private func chooseFileButton(_ name: String, in window: NSWindow) async throws {
        let content = try #require(window.attachedSheet?.contentView)
        try accessibleAlertButton(name, in: content).performClick(nil)
        try await waitFor("file sheet dismissal") { window.attachedSheet == nil }
        await drainTerminalCallbacks()
    }

    @Test
    func prismRechecksTheVisibleTokenBeforeOpening() async throws {
        try await withFileLink(script: repaintFileAsSuffix) { view, window, file in
            let session = view.smokeSession
            session.links.open = { _ in Issue.record("Opened a clipped path") }
            let target = try #require(session.targets.snapshot())
            try await view.clickFileLink(in: window)
            try Data().write(to: file.deletingLastPathComponent().appending(path: "advance"))
            try await eventually(
                session.machine.viewportClips.first?.start == true
                    && view.string.hasPrefix("./read.txt"))
            #expect(session.targets.snapshot() === target)
            #expect(session.links.token(at: 3) == nil)
            try await chooseFileButton("Open File", in: window)
        }
    }

    @Test
    func prismRequiresConfirmationAndDismissesItWhenTheChildStops() async throws {
        try await withFileLink(longPath: true) { view, window, _ in
            view.smokeSession.links.open = { _ in Issue.record("Unexpected open") }
            try await view.clickFileLink(in: window)
            let content = try #require(window.attachedSheet?.contentView)
            let text = try #require(firstSubview(NSTextView.self, in: content))
            try #require(
                text.delegate?.textView?(
                    text, doCommandBy: #selector(NSResponder.insertNewline(_:)))
                    == true)
            try await waitFor("Return cancels") { window.attachedSheet == nil }
            try await view.clickFileLink(in: window)
            view.smokeSession.close()
            try await waitFor("close cancels") { window.attachedSheet == nil }
        }
    }

    enum LinkKind { case file, web }
    typealias LinkRow = (LinkKind, String, [Bool], [PrismLinks.RowClip], [(Int, String?)])

    @Test(arguments: linkRows)
    func prismOnlyOffersIntactLinks(
        _ kind: LinkKind, in text: String, joins: [Bool], clips: [PrismLinks.RowClip],
        matches: [(Int, String?)]
    ) {
        for (index, expected) in matches {
            let token =
                kind == .file
                ? PrismLinks.token(in: text, at: index, joins: joins, clips: clips)
                : PrismLinks.webAddress(in: text, at: index, joins: joins, clips: clips)?
                    .absoluteString
            #expect(token == expected, "UTF-16 offset \(index)")
        }
    }

    nonisolated private static var linkRows: [LinkRow] {
        let suffix = "/guide.txt"
        let address = "https://example.org\n" + suffix
        let clipped = "界 ./ok /guide.txt\n/suffix ../other"
        let clips = [(start: false, end: true), (start: true, end: false)]
        let intact: [(Int, String?)] = [(5, "./ok"), (10, nil), (20, nil), (29, "../other")]
        let paths = "x ./path /tmp/a ../b"
        let offsets: [(Int, String?)] = [
            (0, nil), (1, nil), (5, "./path"), (12, "/tmp/a"), (18, "../b"),
            (paths.utf16.count, nil),
        ]
        let url = "http://localhost:8080/docs"
        let wrapped = "🐇 http://local\nhost:8080/docs"
        let joined = [false, true]
        return [
            (.file, address, joined, [], [(23, nil)]),
            (.file, address, [false, false], [], [(23, suffix)]),
            (.file, suffix, [true], [], [(3, nil)]), (.file, suffix, [false], [], [(3, suffix)]),
            (.file, "./gui\nde.txt", joined, [], [(7, "./guide.txt")]),
            (.file, clipped, [false, false], clips, intact),
            (.file, clipped, joined, clips, intact),
            (.file, "./guide.txt", [], [clips[0]], [(2, nil)]),
            (.file, "./guide.txt", [], [clips[1]], [(2, nil)]),
            (.file, paths, [], [], offsets),
            (.web, wrapped, joined, [], [(21, url)]), (.web, wrapped, [], [], [(21, nil)]),
            (.web, wrapped, joined, [clips[0]], [(21, nil)]),
            (.web, url, [true], [], [(3, nil)]), (.web, "(" + url + ")", [], [], [(0, nil)]),
        ]
    }
}

private let repaintFileAsSuffix = #"""
    printf './read.txt'
    while [ ! -f advance ]; do /bin/sleep 0.02; done
    set -- $(/bin/stty size)
    printf '\033[H\033[2K%*s./read.txt\033[H\033[M' "$2" x
    IFS= read -r line
    """#

extension PrismTerminalView {
    fileprivate func checkRevokedDrop() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let info = FileDropDraggingInfo(board)
        let target = try #require(smokeSession.targets.snapshot())
        try checkFileDrag(info)
        try #require(smokeSession.targets.snapshot() === target)
        let pending = DeferredScreenshotPromiseFixture()
        try #require(receiveDrop([.promise(pending)], for: target))
        try #require(smokeSession.send([120]))
        let folder = try #require(pending.destination)
        try pending.finishWriting()
        try await eventually(!FileManager.default.fileExists(atPath: folder.path))
        try #require(!receiveDrop([.promise(pending)], for: target))
        try #require(smokeSession.send([13]))
        try await waitForText("got<'/bin/ls'x>", for: "the child to check its input")
    }

    fileprivate func checkFileDrag(_ info: FileDropDraggingInfo) throws {
        #expect(!prepareForDragOperation(info))
        #expect(!performDragOperation(info))
        try #require(info.draggingPasteboard.writeObjects([URL(filePath: "/bin/ls") as NSURL]))
        info.draggingSourceOperationMask = .move
        #expect(draggingEntered(info).isEmpty)
        info.draggingSourceOperationMask = .copy
        #expect(draggingUpdated(info) == .copy)
        #expect(prepareForDragOperation(info))
        try #require(performDragOperation(info))
    }

    fileprivate func clickFileLink(in window: NSWindow) async throws {
        try commandClick()
        try await waitFor("file confirmation") { window.attachedSheet != nil }
    }
}
