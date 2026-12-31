@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func exportScrollbackOpensASavePanelOnTheOriginatingWindow() async throws {
        let (app, _, window) = try AppFixture(.waitingForInput).openWindow()
        let item = try app.exportScrollbackItem()
        item.menu?.update()
        #expect(item.isEnabled)
        try app.sendExport(item)
        try await eventually(window.attachedSheet is NSSavePanel)
        let panel = try #require(window.attachedSheet as? NSSavePanel)
        defer { panel.cancel(nil) }
        #expect(panel.nameFieldStringValue == "Scrollback.txt")
        #expect(panel.allowedContentTypes == [.plainText])
        item.menu?.update()
        #expect(!item.isEnabled)
        let blocked = ExportDestinationProbe()
        app.delegate.scrollbackExports.chooseDestination = blocked.choose
        try app.sendExport(item)
        #expect(blocked.window == nil)
    }

    @Test
    func exportScrollbackSavesOnlyTheFocusedPanesContentsAtInvocation() async throws {
        let directory = try makeExportDirectory()
        let app = AppFixture(scrollbackExportShell)
        defer {
            app.close()
            try? FileManager.default.removeItem(at: directory)
        }
        let controller = try #require(app.delegate.controllers.first)
        let sibling = controller.terminal
        let split = try app.splitRight(in: controller)
        sibling.send(txt: "sibling\n")
        split.send(txt: "history\n")
        try await sibling.waitForTranscript("other-pane-marker")
        try await split.waitForTranscript("snapshot-ready")
        try requireConcealed("concealed-兔", in: split)
        #expect(split.session.hasScrollableHistory)

        let chooser = try app.chooseExportDestination(on: split)
        split.send(txt: "late\n")
        try await split.waitForTranscript("late-output-marker")
        let text = try await saveExport(chooser, to: directory)
        #expect(text.contains("history-marker") && text.contains("after-concealed"))
        #expect(!text.contains("concealed-兔") && !text.contains("other-pane-marker"))
        #expect(!text.contains("late-output-marker"))
        #expect(text.contains("\n" + String(repeating: " ", count: 13) + "after-concealed\n"))
        #expect(text.contains("log-" + String(repeating: "x", count: 120)))
    }

    private func requireConcealed(_ text: String, in pane: PrismTerminalView) throws {
        let cells = pane.session.machine.viewportContent.flatMap { $0 }.filter {
            $0.style.concealed
        }
        try #require(cells.map(\.text).joined() == text)
        #expect(!pane.transcript.contains(text))
    }

    @Test
    func exportScrollbackKeepsTheHiddenNormalBufferOutOfAnAlternateScreenExport() async throws {
        let directory = try makeExportDirectory()
        let app = AppFixture(scrollbackExportShell)
        defer {
            app.close()
            try? FileManager.default.removeItem(at: directory)
        }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        terminal.send(txt: "history\n")
        try await terminal.waitForTranscript("history-marker")
        terminal.send(txt: "alternate\n")
        try await terminal.waitForTranscript("alternate-screen-marker")
        let chooser = try app.chooseExportDestination(on: terminal)
        let text = try await saveExport(chooser, to: directory)
        #expect(text.contains("alternate-screen-marker"))
        #expect(!text.contains("history-marker") && !text.contains("after-concealed"))
    }

    @Test
    func exportScrollbackPreservesIndependentRowsInsideTerminalMargins() async throws {
        let (_, terminal) = try AppFixture(scrollbackExportShell).openTerminal()
        terminal.send(txt: "margins\n")
        try await terminal.waitForTranscript("continued")
        let expected = "12345678901234567890  sidebar\ncontinued"
        try #require(terminal.transcript.contains(expected))
        let text = String(decoding: terminal.session.scrollbackExportData(), as: UTF8.self)
        #expect(text.contains(expected))
    }

    @Test(arguments: [false, true])
    func exportScrollbackReportsWriteFailuresEvenIfTheOriginWindowIsHidden(hidden: Bool)
        async throws
    {
        let directory = try makeExportDirectory()
        let app = AppFixture(scrollbackExportShell)
        defer {
            app.close()
            try? FileManager.default.removeItem(at: directory)
        }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        let window = try #require(terminal.window)
        let chooser = try app.chooseExportDestination(on: terminal)
        let destination = directory.appending(path: "missing/transcript.txt")
        if hidden {
            window.orderOut(nil)
            try await expectModalExportError(chooser, at: destination)
        } else {
            try chooser.select(destination)
            try await expectExportErrorSheet(in: window)
        }
        #expect(!FileManager.default.fileExists(atPath: destination.path))
    }

    private func expectModalExportError(_ chooser: ExportDestinationProbe, at destination: URL)
        async throws
    {
        let alert = AppModalAlertProbe()
        let timer = Timer(timeInterval: 0, repeats: false) { _ in
            MainActor.assumeIsolated { alert.inspectAndDismiss() }
        }
        RunLoop.main.add(timer, forMode: .modalPanel)
        defer { timer.invalidate() }
        try chooser.select(destination)
        try await eventually(alert.labels != nil && NSApplication.shared.modalWindow == nil)
        #expect(alert.labels?.contains("Couldn’t Export Scrollback") == true)
    }

    func expectExportErrorSheet(in window: NSWindow) async throws {
        try await waitFor("the export failure sheet") { window.attachedSheet != nil }
        let sheet = try #require(window.attachedSheet)
        defer { window.endSheet(sheet) }
        let content = try #require(sheet.contentView)
        #expect(textValues(in: content).contains("Couldn’t Export Scrollback"))
    }

    func makeExportDirectory() throws -> URL {
        let directory = URL(filePath: "/private/tmp/moon-rabbit-export-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        return directory
    }

    private func saveExport(_ chooser: ExportDestinationProbe, to directory: URL) async throws
        -> String
    {
        let bytes = try await saveExportBytes(chooser, to: directory)
        return try #require(String(data: bytes, encoding: .utf8))
    }

    func saveExportBytes(_ chooser: ExportDestinationProbe, to directory: URL) async throws
        -> Data
    {
        let destination = directory.appending(path: "transcript.txt")
        try chooser.select(destination)
        try await eventually(FileManager.default.fileExists(atPath: destination.path))
        return try Data(contentsOf: destination)
    }
}

@MainActor
final class ExportDestinationProbe {
    private(set) weak var window: NSWindow?
    private(set) var proposals: [URL?] = []
    private var reply: ScrollbackDestinationReply?

    func choose(in window: NSWindow, previous: URL?, reply: @escaping ScrollbackDestinationReply) {
        self.window = window
        proposals.append(previous)
        self.reply = reply
    }

    func select(_ destination: URL?) throws {
        let complete = try #require(reply)
        reply = nil
        complete(destination)
    }
}

let scrollbackExportShell = shellFixture(
    #"""
    /bin/stty -echo || exit 1
    while IFS= read -r command; do
        case "$command" in
            sibling) printf 'other-pane-marker\n' ;;
            history)
                printf 'history-marker\n'
                row=0
                while [ "$row" -lt 120 ]; do
                    printf 'line %s\n' "$row"
                    row=$((row + 1))
                done
                printf '\033[8mconcealed-兔\033[28m after-concealed\n'
                printf 'log-'; printf '%120s' ' ' | /usr/bin/tr ' ' x
                printf '\nsnapshot-ready\n' ;;
            late) printf 'late-output-marker\n' ;;
            alternate) printf '\033[?1049h\033[Halternate-screen-marker\n' ;;
            margins)
                printf '\033[1;3r\033[1;23Hsidebar\033[1;1H12345678901234567890\033[2;1Hcontinued' ;;
        esac
    done
    """#)

extension AppFixture {
    func chooseExportDestination(on view: PrismTerminalView) throws -> ExportDestinationProbe {
        let window = try #require(view.window)
        let chooser = ExportDestinationProbe()
        delegate.scrollbackExports.chooseDestination = chooser.choose
        try sendExport(exportScrollbackItem())
        #expect(chooser.window === window)
        return chooser
    }

    fileprivate func exportScrollbackItem() throws -> NSMenuItem {
        let fileMenu = try #require(application.mainMenu?.item(withTitle: "File")?.submenu)
        let item = try #require(fileMenu.item(withTitle: "Export Scrollback…"))
        #expect(item.target === delegate)
        #expect(item.keyEquivalent.lowercased() == "s")
        #expect(item.keyEquivalentModifierMask == [.command, .shift])
        return item
    }

    fileprivate func sendExport(_ item: NSMenuItem) throws {
        try dispatch(item)
    }
}

extension PrismTerminalView {
    func waitForTranscript(_ marker: String) async throws {
        try await expectOutput(marker, in: transcript)
    }
}
