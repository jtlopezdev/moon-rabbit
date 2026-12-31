// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension PrismSession {
    func verifyRecordedInput(_ expected: Data, writes: Int, at file: URL) async throws {
        // The child can log a byte before DispatchIO reports its completion.
        // Observe both sides before the test is allowed to send another key.
        try await waitFor("the completed PTY writes and the child's input") {
            guard self.writer.isIdle else { return false }
            return (try? Data(contentsOf: file).count) ?? -1 >= expected.count
        }
        try #require(try Data(contentsOf: file) == expected)
        try #require(process.total == expected.count)
        try #require(process.sendCount == writes)
    }
}

extension TerminalWindowTests {
    func withEvidenceSplit(_ verify: (SharingSplit) async throws -> Void) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let shell = shellFixture(#"/bin/stty raw -echo && printf 'ready' && exec /bin/cat"#)
        let fixture = SelectionFixture(plan: shell.startingIn(home.path))
        defer { fixture.close() }
        let job = rawInputReader(in: home, bracketed: true)
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        let view = split.human.terminal
        try await eventually(
            view.string.hasPrefix("ready")
                && split.recipient.terminal.string.contains("input-ready"))
        try fixture.app.press(.focusOtherPane, in: split.window)
        try #require(split.window.firstResponder === view && view.clipboard === fixture.board)
        let search = NSPasteboard.withUniqueName()
        defer { search.releaseGlobally() }
        view.findPasteboard = search
        try await verify(split)
        await drainTerminalCallbacks()
        try #require(split.recipient.process.sendCount == 0)
        try #require(try Data(contentsOf: split.bytes).isEmpty)
    }
}

/// Only tests which actually keep or share a passage need the installed app menus.
@MainActor
protocol FindEvidenceSource {
    var human: PrismSession { get }
}

extension SharingSplit: FindEvidenceSource {}

struct HostedFindSplit: FindEvidenceSource {
    let app: HostedCommandWindow
    let human: PrismSession
    let recipient: PrismSession
    var window: TerminalWindow { app.window }
}

extension TerminalWindowTests {
    func withHostedFindSplit(_ verify: (HostedFindSplit) async throws -> Void) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let shell = shellFixture(#"/bin/stty raw -echo && printf 'ready' && exec /bin/cat"#)
        let app = try HostedCommandWindow(shell.startingIn(home.path), makeSession: startupSession)
        defer { app.close() }
        let human = try #require(app.controller.activePane.session as? PrismSession)
        try app.split(.right, launching: rawInputReader(in: home, bracketed: true))
        let recipient = try #require(app.controller.activePane.session as? PrismSession)
        try #require(human.terminal.clipboard.name != .general)
        try #require(
            recipient !== human && human.terminal.clipboard === recipient.terminal.clipboard)
        try await waitFor("two controlled PTYs") {
            human.terminal.string.hasPrefix("ready")
                && recipient.terminal.string.contains("input-ready")
        }
        try app.focusOtherPane()
        try #require(app.window.firstResponder === human.terminal)
        try await verify(HostedFindSplit(app: app, human: human, recipient: recipient))
        await drainTerminalCallbacks()
        try #require(recipient.process.sendCount == 0)
        try #require(try Data(contentsOf: home.appending(path: "bytes")).isEmpty)
    }
}

extension FindEvidenceSource {
    func findEvidence(_ query: String, forward: Bool) {
        let view = human.terminal
        view.findPasteboard.clearContents()
        #expect(view.findPasteboard.setString(query, forType: .string))
        let item = NSMenuItem()
        item.tag = Int((forward ? NSFindPanelAction.next : .previous).rawValue)
        view.performFindPanelAction(item)
    }

    func displayEvidence(_ body: String, until marker: String) async throws {
        let view = human.terminal
        let revision = human.liveRevision
        try #require(human.send(Array(("\u{1B}[H\u{1B}[2J" + body).utf8)))
        try await waitFor("a quiet controlled frame") {
            human.liveRevision != revision && view.displayedRevision == human.liveRevision
                && view.string.contains(marker)
        }
    }
}

enum ReviewButton: String {
    case check = "Check"
    case next = "Next"
    case firstRun = "Check Run 1"
}

struct ExpectedRow: Decodable {
    let source: String
    let item: String?
    let file: String?
    let line: Int
    let selected: String
    let next: Bool
    let opened: Int

    static func run(
        _ run: Int, _ item: String, _ line: Int, _ text: String,
        then: (next: Bool, opened: Int) = (false, 1)
    ) -> Self {
        .init(
            source: "Run \(run)", item: item, file: nil, line: line, selected: text,
            next: then.next, opened: then.opened)
    }

    static func input(_ line: Int, _ text: String, next: Bool = false, opened: Int = 1) -> Self {
        .init(
            source: "Your lines", item: nil, file: nil, line: line, selected: text, next: next,
            opened: opened)
    }

    static func file(_ run: Int, _ file: String, next: Bool = false, opened: Int = 1) -> Self {
        .init(
            source: "Run \(run)", item: nil, file: file, line: 2, selected: "limit = 25",
            next: next, opened: opened)
    }

    static let failure = run(1, "c1", 9, "AssertionError: 7 != 25")
}

/// Both clients use the same reader. Each action must produce the right source,
/// selection and visible text without sending a single additional byte.
@MainActor
protocol EvidenceScenario: AnyObject {
    var panel: TerminalDraftPanel? { get }
    var clientName: String { get }
    func press(_ title: String) throws
    func verifyInput() async throws
    var expected: Data { get set }
    var writes: Int { get set }
}

extension EvidenceScenario {
    /// Wait for both the app writer and the real child before the next action.
    func verifyWrite(_ text: String) async throws {
        expected.append(contentsOf: text.utf8)
        writes += 1
        try await verifyInput()
    }

    func verifyPaste(_ prompt: String) async throws {
        try await verifyWrite("\u{1b}[200~\(prompt)\u{1b}[201~")
    }

    func follow(_ stops: [ExpectedRow], at location: SourceLocation = #_sourceLocation) async throws
    {
        for (i, stop) in stops.enumerated() {
            try await inspect(i == 0 ? .check : .next, stop, at: location)
        }
    }

    @discardableResult
    func inspect(
        _ button: ReviewButton, _ expected: ExpectedRow,
        at location: SourceLocation = #_sourceLocation
    ) async throws -> KeptTextView {
        try press(button.rawValue)
        try await waitFor("\(button.rawValue) to show \(expected.source), line \(expected.line)") {
            self.panel?.visit?.displayed != nil
        }
        let visit = try #require(panel?.visit, sourceLocation: location)
        let source = try #require(visit.displayed, sourceLocation: location)
        let row = try #require(source.row, sourceLocation: location)
        try #require(source.name == expected.source, sourceLocation: location)
        try #require(row.number == expected.line, sourceLocation: location)
        let id = (expected.item ?? expected.file).map(EvidenceSource.ID.init)
        try #require(source.source?.id == id, sourceLocation: location)
        if let file = expected.file {
            try visit.checkFile(file, expected.source, location)
        }
        let view = try #require(visit.selectedView, sourceLocation: location)
        try #require(view.selectedRange() == row.range, sourceLocation: location)
        let selected = (view.string as NSString).substring(with: row.range)
        try #require(selected == expected.selected, sourceLocation: location)
        _ = try assertVisibleGlyphs(row.range, in: view)
        try await verifyInput()
        try #require(panel?.visit === visit, sourceLocation: location)
        try #require(visit.hasNext == expected.next, sourceLocation: location)
        #expect(visit.results.count == expected.opened, sourceLocation: location)
        return view
    }

    func choices(_ count: Int, at location: SourceLocation = #_sourceLocation) async throws
        -> EvidenceVisit
    {
        try press("Check")
        try await waitFor("\(count) choices before jumping to any row") {
            self.panel?.visit?.choices.count == count
        }
        let visit = try #require(panel?.visit, sourceLocation: location)
        try #require(visit.displayed == nil && visit.selectedView == nil, sourceLocation: location)
        return visit
    }

    func expectRefusal(_ issue: EvidenceIssue, at location: SourceLocation = #_sourceLocation)
        async throws
    {
        try press("Check")
        let message = issue.message(for: clientName)
        try await waitFor(message) { self.panel?.visit?.reader?.textView.string == message }
        let visit = try #require(panel?.visit, sourceLocation: location)
        try #require(
            visit.displayed == nil && visit.choices.isEmpty && visit.results.isEmpty,
            sourceLocation: location)
        try await finishCheck()
    }

    func finishCheck() async throws {
        try press("Done")
        try await verifyInput()
    }
}
