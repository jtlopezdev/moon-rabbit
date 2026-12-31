import Carbon.HIToolbox

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func relativeFileClickOffersTheShellFolderWhenThereIsNoDirectoryReport() async throws {
        let fixture = try RelativeFileFixture()
        defer { fixture.remove() }
        let app = confirmationOnly(fixture.plan)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let sheet = try await relativeFileSheet(for: fixture, in: controller)
        let content = try #require(sheet.contentView)
        let label = try #require(firstSubview(TerminalTextLabel.self, in: content))
        #expect(label.stringValue == fixture.file.path)
        #expect(label.visibleRect.contains(label.bounds))
        try expectFeedbackContrast(label)
        let size = NSSize(width: label.bounds.width, height: .greatestFiniteMagnitude)
        let cell = try #require(label.cell)
        #expect(
            cell.cellSize(forBounds: NSRect(origin: .zero, size: size)).height
                <= label.bounds.height)
    }

    @Test(arguments: [false, true])
    func longFilePathKeepsBothEndsAndCancelReachable(useEscape: Bool) async throws {
        let fixture = try RelativeFileFixture()
        defer { fixture.remove() }
        let folder = String(repeating: "W", count: 180)
        let parent = fixture.directory.appendingPathComponent(folder).appendingPathComponent(folder)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let file = parent.appendingPathComponent(fixture.file.lastPathComponent)
        try FileManager.default.copyItem(at: fixture.file, to: file)
        let app = confirmationOnly(fixture.plan.startingIn(parent.path))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let sheet = try await relativeFileSheet(for: fixture, in: controller)
        try await eventually(sheet.firstResponder is NSTextView)
        let content = try #require(sheet.contentView)
        try verifyLongDestination(file.path, label: "File path", in: content, app: app)
        let cancel = try accessibleAlertButton("Cancel", in: content)
        #expect(sheet.defaultButtonCell?.controlView === cancel)
        try await cancelDestination(in: sheet, app: app, useEscape: useEscape)
        try await eventually(controller.window?.attachedSheet, equals: nil)
        await drainTerminalCallbacks()
        #expect(controller.window?.firstResponder === controller.terminal)
    }

    private func cancelDestination(in sheet: NSWindow, app: AppFixture, useEscape: Bool)
        async throws
    {
        if useEscape {
            let parent = try #require(sheet.sheetParent)
            let tab = try app.keyEvent("\t", keyCode: UInt16(kVK_Tab), in: sheet, modifiers: [])
            app.application.sendEvent(tab)
            await drainTerminalCallbacks()
            try #require(parent.attachedSheet === sheet)
            try app.sendEscape(to: sheet)
        } else {
            let enter = try app.keyEvent(
                "\r", keyCode: UInt16(kVK_Return), in: sheet, modifiers: [])
            app.application.sendEvent(enter)
        }
    }

    private func confirmationOnly(_ plan: ShellLaunchPlan) -> AppFixture {
        AppFixture(plan) { frame in
            let session = PrismSession(frame: frame)
            session.links.open = { _ in Issue.record("Unexpected file open") }
            return session
        }
    }

    enum FileAction: CaseIterable {
        case approve, cancel, close, changeDirectory, exit
    }

    @Test(arguments: FileAction.allCases)
    func relativeFileConfirmation(action: FileAction) async throws {
        let fixture = try RelativeFileFixture()
        defer { fixture.remove() }
        if action == .close || action == .changeDirectory { try fixture.prepareAnotherDirectory() }
        var opened: [URL] = []
        let app = AppFixture(fixture.plan)
        defer { app.close() }
        let (controller, window) = try app.firstWindow()
        controller.terminal.session.links.open = { opened.append($0) }
        let sheet = try await relativeFileSheet(
            for: fixture, in: controller, immediate: action == .approve || action == .cancel)
        defer { if window.attachedSheet === sheet { window.endSheet(sheet) } }
        #expect(opened.isEmpty)
        if action == .exit {
            controller.terminal.send(txt: "exit\n")
        } else {
            try await respond(action, to: sheet, in: controller)
        }
        try await waitFor("the confirmation to close") {
            window.attachedSheet == nil
                && (action != .exit || window.title == "Moon Rabbit — Shell exited")
        }
        await drainTerminalCallbacks()
        #expect(opened == (action == .approve ? [fixture.file] : []))
    }

    private func respond(
        _ action: FileAction, to sheet: NSWindow, in controller: TerminalWindowController
    ) async throws {
        let view = try #require(sheet.contentView)
        let button = try #require(alertButton(action == .cancel ? "Cancel" : "Open File", in: view))
        if action == .close { return controller.closeSession() }
        if action == .changeDirectory {
            let terminal = controller.terminal
            try await terminal.sendLine(
                "change", until: terminal.visibleRowsText(0..<4).contains("folder-changed"))
        }
        button.performClick(nil)
    }

    @Test
    func missingRelativeFileShowsAnUnavailableMessage() async throws {
        let fixture = try RelativeFileFixture()
        defer { fixture.remove() }
        try FileManager.default.removeItem(at: fixture.file)
        let app = confirmationOnly(fixture.plan)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let sheet = try await relativeFileSheet(for: fixture, in: controller)
        let view = try #require(sheet.contentView)
        #expect(textValues(in: view).contains("Relative file unavailable"))
        try #require(alertButton("OK", in: view)).performClick(nil)
    }

    private func relativeFileSheet(
        for fixture: RelativeFileFixture, in controller: TerminalWindowController,
        immediate: Bool = false
    ) async throws -> NSWindow {
        let window = try #require(controller.window)
        let terminal = controller.terminal
        try await eventually(terminal.visibleRowsText(0..<1), equals: [fixture.displayedLink])
        try #require(terminal.session.links.link(at: 2) == .path(fixture.displayedLink))
        try clickTerminalLink(in: terminal, window: window)
        if !immediate { try await eventually(window.attachedSheet?.isVisible, equals: true) }
        return try #require(window.attachedSheet)
    }
}

extension TerminalWindowTests {
    @Test
    func ordinaryLinksKeepTheDefaultRoute() throws {
        let session = PrismSession.child()
        session.launch(.waitingForInput)
        let view = session.terminal
        let path = "/tmp/relative.swift:12"
        let address = "https://example.com/terminal"
        let url = try #require(URL(string: address))
        view.feed(text: path + " \u{1b}]8;;./relative.swift:12\u{7}label\u{1b}]8;;\u{7} " + address)
        let label = path.utf16.count + 1
        #expect(session.links.link(at: 1) == .path(path))
        #expect(session.links.link(at: label) == nil)
        #expect(session.links.link(at: label + 6) == .visible(url))
    }

    @Test
    func directoryReportsNeverFallBackToALocalDirectory() async throws {
        let fixture = try RelativeFileFixture()
        defer { fixture.remove() }
        try fixture.prepareAnotherDirectory()
        let host = try await HostedFileLink(fixture)
        let other = fixture.directory.appendingPathComponent("another-folder")
        let reports = [
            "/private/tmp", "invalid", "file://localhost\(other.path)", "file:relative",
            "file://remote.example.com/private/tmp", "file://remote.example.com",
            "kitty-shell-cwd://localhost/private/tmp", "https://localhost/private/tmp",
        ]
        // Only the foreground shell's folder is trusted. None of these
        // reports may turn a relative path into an automatic open.
        for report in reports {
            host.terminal.feed(text: "\u{1B}]7;\(report)\u{7}")
            try host.request().respond(at: 0)
            #expect(host.opened.isEmpty, "\(report)")
        }
    }

    @Test(arguments: [true, false])
    func finalFileCheckCannotSubstituteAnotherTarget(matches: Bool) async throws {
        let fixture = try RelativeFileFixture()
        defer { fixture.remove() }
        let other = fixture.directory.appendingPathComponent("different.txt")
        try Data("other".utf8).write(to: other)
        let host = try await HostedFileLink(fixture)
        let session = host.terminal.session
        let request = try host.request()
        try #require(host.opened.isEmpty)
        let target = try #require(session.targets.snapshot())
        if !matches {
            host.terminal.feed(text: "\u{1b}[H\u{1b}[2K./different.txt")
            try #require(session.links.link(at: 2) == .path("./different.txt"))
        }
        try #require(session.targets.snapshot() === target)
        try request.respond(at: 1)
        #expect(host.opened == (matches ? [fixture.file] : []))
    }

    @Test
    func delayedDefaultOpenCannotFallBackAfterTheDirectoryReportIsCleared() async throws {
        let fixture = try RelativeFileFixture()
        defer { fixture.remove() }
        try fixture.prepareAnotherDirectory()
        let host = try await HostedFileLink(fixture)
        let terminal = host.terminal
        terminal.feed(text: "\u{1B}]7;file://localhost\(fixture.directory.path)\u{7}")
        try host.request().respond(at: 1)
        try #require(host.opened == [fixture.file])

        let request = try host.request()
        let target = try #require(terminal.session.targets.snapshot())
        // Change directories without invalidating consent by typing in the view.
        terminal.process.write(Array("change\n".utf8)) { _ in }
        try await terminal.expectVisibleLine("folder-changed")
        terminal.feed(text: "\u{1B}]7;\u{7}")
        try #require(terminal.session.targets.snapshot() === target)
        try request.respond(at: 1)
        #expect(host.opened == [fixture.file])
    }
}
