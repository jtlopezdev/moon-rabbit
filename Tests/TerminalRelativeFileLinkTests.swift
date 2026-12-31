import Carbon.HIToolbox

@testable import MoonRabbit
@testable import SwiftTerm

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
            SwiftTermSession(
                frame: frame, openRelativeFile: { _, _ in Issue.record("Unexpected file open") })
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
        let app = AppFixture(fixture.plan) { frame in
            SwiftTermSession(frame: frame, openRelativeFile: { _, url in opened.append(url) })
        }
        defer { app.close() }
        let (controller, window) = try app.firstWindow()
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
        let app = AppFixture(fixture.plan)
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
    )
        async throws -> NSWindow
    {
        let window = try #require(controller.window)
        let terminal = controller.terminal
        try await eventually(terminal.visibleRowsText(0..<1), equals: [fixture.displayedLink])
        try clickRelativeLink(in: terminal, window: window)
        if !immediate { try await eventually(window.attachedSheet?.isVisible, equals: true) }
        return try #require(window.attachedSheet)
    }
}

extension TerminalWindowTests {
    @Test
    func ordinaryLinksKeepTheDefaultRoute() {
        let terminal = LocalProcessTerminalView(frame: .zero)
        var directoryReads = 0
        let directory: () -> String? = {
            directoryReads += 1
            return "/private/tmp"
        }
        let absolute = TerminalLinkRequest(
            link: "/tmp/relative.swift:12", params: [:], isExplicit: false)
        let explicit = TerminalLinkRequest(
            link: "./relative.swift:12", params: [:], isExplicit: true)
        let url = TerminalLinkRequest(link: "https://example.com", params: [:], isExplicit: false)
        for request in [absolute, explicit, url] {
            #expect(
                terminal.unreportedRelativeFileCandidate(for: request, directory: directory) == nil)
        }
        #expect(directoryReads == 0)
    }

    @Test
    func directoryReportsNeverFallBackToALocalDirectory() {
        let terminal = LocalProcessTerminalView(frame: .zero)
        let request = TerminalLinkRequest(
            link: "./relative.swift:12", params: [:], isExplicit: false)
        let reports: [(String, TerminalRelativeFileCandidate?)] = [
            ("/private/tmp", nil), ("invalid", .unavailable),
            ("file://localhost/private/tmp", nil), ("file:relative", .unavailable),
            ("file://remote.example.com/private/tmp", nil),
            ("file://remote.example.com", .unavailable),
            ("kitty-shell-cwd://localhost/private/tmp", nil),
            ("https://localhost/private/tmp", .unavailable),
        ]
        for (report, expected) in reports {
            terminal.feed(text: "\u{1B}]7;\(report)\u{7}")
            let candidate = terminal.unreportedRelativeFileCandidate(for: request) {
                Issue.record("Unexpected local directory lookup for \(report)")
                return "/private/tmp"
            }
            #expect(candidate == expected, "\(report)")
        }
    }

    @Test(arguments: [true, false])
    func finalFileCheckCannotSubstituteAnotherTarget(matches: Bool) {
        let confirmed = URL(fileURLWithPath: "/private/tmp/confirmed.txt")
        let checked = matches ? confirmed : URL(fileURLWithPath: "/private/tmp/different.txt")
        var opened: [URL] = []
        let policy = TerminalLinkPolicy(
            check: { link, approve in
                #expect(link == confirmed.absoluteString)
                approve(checked)
            },
            open: { opened.append($0) },
            isAllowed: { $0 == confirmed.absoluteString })
        let request = TerminalLinkRequest(
            link: "./confirmed.txt", params: [:], isExplicit: false, policy: policy)

        request.openConfirmedFile(confirmed)
        #expect(opened == (matches ? [confirmed] : []))
    }

    @Test
    func delayedDefaultOpenCannotFallBackAfterTheDirectoryReportIsCleared() async throws {
        let fixture = try RelativeFileFixture()
        defer { fixture.remove() }
        let terminal = CapturingLinkView(frame: .zero)
        terminal.requiresReportedDirectoryForRelativeFileLinks = true
        terminal.feed(text: "\u{1B}]7;file://localhost\(fixture.directory.path)\u{7}")
        var opened: [URL] = []
        terminal.activateLink(fixture.displayedLink, params: [:], isExplicit: false) { _, _, _ in
            Issue.record("An invalidated link should be discarded quietly")
        } open: {
            opened.append($0)
        }
        let request = try #require(terminal.request)
        request.openDefault()
        #expect(opened == [fixture.file])

        terminal.feed(text: "\u{1B}]7;\u{7}")
        request.openDefault()
        await drainTerminalCallbacks()
        #expect(opened == [fixture.file])
    }
}

@MainActor
private final class CapturingLinkView: LocalProcessTerminalView {
    var request: TerminalLinkRequest?

    override func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {
        self.request = request
    }
}
