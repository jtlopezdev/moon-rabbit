import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func exportScrollbackOpensASavePanelOnTheOriginatingWindow() async throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let item = try exportScrollbackItem(in: app)
        item.menu?.update()
        #expect(item.isEnabled)
        try sendExport(item, in: app)
        try await waitFor("an Export Scrollback save panel on the terminal window") {
            window.attachedSheet is NSSavePanel
        }
        let panel = try #require(window.attachedSheet as? NSSavePanel)
        defer { panel.cancel(nil) }
        #expect(panel.nameFieldStringValue == "Scrollback.txt")
        #expect(panel.allowedContentTypes == [.plainText])
        item.menu?.update()
        #expect(!item.isEnabled)
        let blocked = ExportDestinationProbe()
        app.delegate.scrollbackExports.chooseDestination = blocked.choose
        try sendExport(item, in: app)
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
        try await waitForTranscript("other-pane-marker", in: sibling)
        try await waitForTranscript("snapshot-ready", in: split)
        try #require(rawTranscript(split).contains("concealed-兔"))
        #expect(split.canScroll)

        let chooser = try chooseExportDestination(on: split, in: app)
        split.send(txt: "late\n")
        try await waitForTranscript("late-output-marker", in: split)
        let text = try await saveExport(chooser, to: directory)
        #expect(text.contains("history-marker") && text.contains("after-concealed"))
        #expect(!text.contains("concealed-兔") && !text.contains("other-pane-marker"))
        #expect(!text.contains("late-output-marker"))
        #expect(text.contains("\n" + String(repeating: " ", count: 13) + "after-concealed\n"))
        #expect(text.contains("log-" + String(repeating: "x", count: 120)))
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
        try await waitForTranscript("history-marker", in: terminal)
        terminal.send(txt: "alternate\n")
        try await waitForTranscript("alternate-screen-marker", in: terminal)
        let chooser = try chooseExportDestination(on: terminal, in: app)
        let text = try await saveExport(chooser, to: directory)
        #expect(text.contains("alternate-screen-marker"))
        #expect(!text.contains("history-marker") && !text.contains("after-concealed"))
    }

    @Test
    func exportScrollbackPreservesIndependentRowsInsideTerminalMargins() async throws {
        let app = AppFixture(scrollbackExportShell)
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        terminal.send(txt: "margins\n")
        try await waitForTranscript("continued", in: terminal)
        let expected = "12345678901234567890  sidebar\ncontinued"
        try #require(rawTranscript(terminal).contains(expected))
        let text = String(decoding: terminal.scrollbackExportData(), as: UTF8.self)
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
        let chooser = try chooseExportDestination(on: terminal, in: app)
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
        try await waitFor("the app-level export failure to close") {
            alert.labels != nil && NSApplication.shared.modalWindow == nil
        }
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

    func chooseExportDestination(on view: LocalProcessTerminalView, in app: AppFixture)
        throws -> ExportDestinationProbe
    {
        let window = try #require(view.window)
        let chooser = ExportDestinationProbe()
        app.delegate.scrollbackExports.chooseDestination = chooser.choose
        try sendExport(exportScrollbackItem(in: app), in: app)
        #expect(chooser.window === window)
        return chooser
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
        try await waitFor("the transcript to be written") {
            FileManager.default.fileExists(atPath: destination.path)
        }
        return try Data(contentsOf: destination)
    }

    var scrollbackExportShell: ShellLaunchPlan {
        shellFixture(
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
                        printf '\033[1;23Hsidebar\033[?69h\033[1;20s\033[1;1H12345678901234567890continued' ;;
                esac
            done
            """#)
    }

    func waitForTranscript(_ marker: String, in terminal: LocalProcessTerminalView)
        async throws
    {
        try await waitFor("the shell to print \(marker)") {
            rawTranscript(terminal).contains(marker)
        }
    }

    private func rawTranscript(_ terminal: LocalProcessTerminalView) -> String {
        String(decoding: terminal.getBufferAsData(), as: UTF8.self)
    }

    private func exportScrollbackItem(in app: AppFixture) throws -> NSMenuItem {
        let fileMenu = try #require(app.application.mainMenu?.item(withTitle: "File")?.submenu)
        let item = try #require(fileMenu.item(withTitle: "Export Scrollback…"))
        #expect(item.target === app.delegate)
        #expect(item.keyEquivalent.lowercased() == "s")
        #expect(item.keyEquivalentModifierMask == [.command, .shift])
        return item
    }

    private func sendExport(_ item: NSMenuItem, in app: AppFixture) throws {
        let action = try #require(item.action)
        try #require(app.application.sendAction(action, to: item.target, from: item))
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
