// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

@MainActor
final class FileChoiceFixture {
    private(set) weak var window: NSWindow?
    private(set) var reply: FilePathReply?

    func choose(in window: NSWindow, reply: @escaping FilePathReply) {
        self.window = window
        self.reply = reply
    }
}

extension AppFixture {
    func fileInsertionItem() throws -> NSMenuItem {
        let menu = try #require(application.mainMenu?.item(withTitle: "Edit")?.submenu)
        menu.update()
        return try #require(menu.item(withTitle: "Insert File Paths…"))
    }

    func insertFilePaths() throws {
        let item = try fileInsertionItem()
        let menu = try #require(item.menu)
        try #require(item.isEnabled)
        menu.performActionForItem(at: menu.index(of: item))
    }

    func beginChoosingFiles(in window: NSWindow) throws -> FilePathReply {
        let choice = FileChoiceFixture()
        delegate.chooseFilePaths = choice.choose
        try insertFilePaths()
        try #require(choice.window === window)
        return try #require(choice.reply)
    }
}

extension TerminalWindowTests {
    @Test
    func cancellingTheFilePickerRestoresFocusWithoutSendingInput() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let app = AppFixture(rawInputReader(in: home))
        defer { app.close() }
        let pane = try await readyInputReader(in: app)
        let window = try #require(pane.window)
        let before = pane.process.sendCount
        try app.insertFilePaths()
        try await waitFor("the file picker in the terminal window") {
            window.attachedSheet is NSOpenPanel
        }
        let panel = try #require(window.attachedSheet as? NSOpenPanel)
        defer { if window.attachedSheet === panel { panel.cancel(nil) } }
        #expect(panel.canChooseFiles && panel.canChooseDirectories && panel.allowsMultipleSelection)
        #expect(panel.prompt == "Insert")
        #expect(panel.message == "Choose files or folders to insert their paths in the terminal.")
        #expect(try !app.fileInsertionItem().isEnabled)
        panel.cancel(nil)
        try await waitFor("the picker to close") { window.attachedSheet == nil }
        #expect(window.firstResponder === pane)
        #expect(pane.process.sendCount == before)
        try app.type("x", keyCode: 7, in: pane)
        try await verifyPastedBytes(Data("x".utf8), at: home.appending(path: "bytes"))
    }

    @Test(arguments: [false, true])
    func acceptingFilePathsAtNativeSheetDismissal(invalid: Bool) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let app = AppFixture(rawInputReader(in: home))
        defer { app.close() }
        let pane = try await readyInputReader(in: app)
        let window = try #require(pane.window)
        let before = pane.process.sendCount
        let file = URL(filePath: invalid ? "/tmp/line\nbreak" : "/tmp/a b")
        try await deliverFileSelection([URL(filePath: "/tmp/first"), file], in: window, app: app)
        if invalid {
            try await dismissPathError(
                "Choose local files or folders without control characters in their names.",
                in: window)
            #expect(pane.process.sendCount == before)
        } else {
            let text = "'/tmp/first' '/tmp/a b'"
            try await verifyPastedBytes(Data(text.utf8), at: home.appending(path: "bytes"))
        }
        #expect(window.firstResponder === pane)
    }

    private func deliverFileSelection(_ files: [URL], in window: NSWindow, app: AppFixture)
        async throws
    {
        let panel = NSOpenPanel()
        // Deliver a controlled selection at AppKit's actual completion boundary.
        app.delegate.chooseFilePaths = { window, reply in
            panel.choosePaths(in: window) { _ in reply(files) }
        }
        try app.insertFilePaths()
        try await waitFor("the file picker") { window.attachedSheet === panel }
        panel.cancel(nil)
        try await waitFor("the panel to finish") { window.attachedSheet !== panel }
    }

    private func dismissPathError(_ message: String, in window: NSWindow) async throws {
        try await waitFor("the file path error") { window.attachedSheet?.isVisible == true }
        let sheet = try #require(window.attachedSheet)
        let content = try #require(sheet.contentView)
        let labels = staticTextValues(in: sheet)
        #expect(labels.contains("Couldn’t Insert File Paths"))
        #expect(labels.contains(message))
        let button = try accessibleAlertButton("OK", in: content)
        button.performClick(nil)
        try await waitFor("the error to close") { window.attachedSheet == nil }
    }
}

extension TerminalWindowTests {
    @Test
    func filePickerExplainsAnUnverifiableRecipientAndDisablesAfterExit() async throws {
        let sessions = CompositionSessions()
        let app = AppFixture(splitFixture, makeSession: sessions.make)
        defer { app.close() }
        let session = try #require(sessions.created.first)
        let window = try #require(session.view.window)
        let picker = FileChoiceFixture()
        app.delegate.chooseFilePaths = picker.choose
        try app.insertFilePaths()
        #expect(picker.window == nil)
        try #require(window.attachedSheet != nil)
        try await dismissPathError(
            "Moon Rabbit can’t verify which program would receive the paths. Try again at the shell prompt.",
            in: window)
        #expect(window.firstResponder === session.view)
        session.exit(0)
        #expect(try !app.fileInsertionItem().isEnabled)
    }

    @Test
    func expiredFilePickerDoesNotReportAnErrorAfterChildExit() async throws {
        let app = AppFixture(shellFixture("printf 'start\\n'; IFS= read -r x"))
        defer { app.close() }
        let pane = try #require(app.delegate.controllers.first?.terminal)
        let window = try #require(pane.window)
        try await waitFor("the original shell") { pane.visibleRowsText(0..<1) == ["start"] }
        let reply = try app.beginChoosingFiles(in: window)
        pane.send(txt: "\n")
        try await waitFor("the shell to exit") { !pane.process.running }
        let before = pane.process.sendCount
        reply([URL(filePath: "/tmp/line\nbreak")])
        await drainTerminalCallbacks()
        #expect(window.attachedSheet == nil)
        #expect(pane.process.sendCount == before)
    }

    @Test
    func insertedPathsCancelAnOlderPendingDrop() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let app = AppFixture(rawInputReader(in: home))
        defer { app.close() }
        let pane = try await readyInputReader(in: app)
        let window = try #require(pane.window)
        let sends = pane.process.sendCount
        let pending = DeferredScreenshotPromiseFixture()
        try #require(pane.receivePromisedFiles([pending]))
        let folder = try #require(pending.destination)
        let reply = try app.beginChoosingFiles(in: window)
        reply([URL(filePath: "/bin/ls")])
        #expect(pane.process.sendCount == sends + 1)
        try pending.finishWriting()
        try await waitFor("the superseded screenshot to be discarded") {
            !FileManager.default.fileExists(atPath: folder.path)
        }
        try await verifyPastedBytes(Data("'/bin/ls'".utf8), at: home.appending(path: "bytes"))
        #expect(pane.process.sendCount == sends + 1)
    }

    @Test(arguments: [false, true])
    func insertQuotedFilePathsInOrderWithoutSubmitting(bracketed: Bool) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let app = AppFixture(rawInputReader(in: home, bracketed: bracketed))
        defer { app.close() }
        let pane = try await readyInputReader(in: app)
        let window = try #require(pane.window)
        let before = pane.process.sendCount
        let files = [
            URL(filePath: "/tmp/it's me.png"),
            URL(filePath: "/tmp/folder", directoryHint: .isDirectory),
        ]
        let paths = #"'/tmp/it'\''s me.png' '/tmp/folder'"#
        let text = bracketed ? "\u{1b}[200~\(paths)\u{1b}[201~" : paths
        for count in 1...2 {
            let reply = try app.beginChoosingFiles(in: window)
            reply(files)
            #expect(pane.process.sendCount == before + count)
            reply(files)
            #expect(pane.process.sendCount == before + count)
        }
        try app.type("x", keyCode: 7, in: pane)
        try await verifyPastedBytes(
            Data((text + text + "x").utf8), at: home.appending(path: "bytes"))
        #expect(pane.process.sendCount == before + 3)
    }

    @Test
    func fileChoicesCannotFollowFocusOrInterveningInput() async throws {
        let app = AppFixture(splitFixture)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let first = controller.terminal
        let second = try app.splitRight(in: controller)
        try await expectSplitGrid(first, marker: "first")
        try await expectSplitGrid(second, marker: "second")
        let files = [URL(filePath: "/tmp/secret")]
        let reply = try app.beginChoosingFiles(in: window)
        let original = second.process.sendCount
        try app.pressFocusPaneShortcut(in: window)
        let sibling = first.process.sendCount
        reply(files)
        #expect(second.process.sendCount == original && first.process.sendCount == sibling)
        let next = try app.beginChoosingFiles(in: window)
        try app.type("x", keyCode: 7, in: first)
        next(files)
        await drainTerminalCallbacks()
        #expect(second.process.sendCount == original && first.process.sendCount == sibling + 1)
        try app.press("f", keyCode: 3, in: window)
        #expect(try !app.fileInsertionItem().isEnabled)
    }
}
