// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonPrism
@testable import MoonRabbit

func prismRanges(_ spans: Range<Int>...) -> [NSValue] {
    spans.map { NSValue(range: NSRange($0)) }
}

func prismCell(_ text: String, width: Int = 1, bold: Bool = false, underline: Bool = false)
    -> PrismCell
{
    var style = LiveStyle()
    style.bold = bold
    style.underline = underline
    return LiveCell(text: text, width: width, style: style)
}

func prismWide(_ text: String) -> [PrismCell] {
    [prismCell(text, width: 2), prismCell("", width: 0)]
}

func prismLine(_ text: String, underline: Bool = false) -> [PrismCell] {
    text.map { prismCell(String($0), underline: underline) }
}

extension TerminalWindowController {
    var prism: PrismTerminalView {
        guard let view = terminalView as? PrismTerminalView else {
            preconditionFailure("Agent workflows must run in Moon Prism")
        }
        return view
    }
}

extension PrismTerminalView {
    convenience init(_ width: CGFloat, _ height: CGFloat) {
        self.init(frame: NSRect(x: 0, y: 0, width: width, height: height))
    }

    func press(
        _ key: String, base: String? = nil, code: Int, flags: NSEvent.ModifierFlags = [],
        window: NSWindow? = nil
    ) throws {
        keyDown(with: try prismKey(key, base: base, code: code, flags: flags, window: window))
    }

    func showRows(
        _ rows: String..., underline: Bool = false, joins: [Bool] = [], revision: UInt64? = nil
    ) {
        let cells = rows.map { prismLine($0, underline: underline) }
        show(cells, cursor: nil, joins: joins, revision: revision)
    }

    func select(_ offsets: Range<Int>) { setSelectedRange(NSRange(offsets)) }

    func findAction(
        _ action: NSFindPanelAction, selecting offsets: Range<Int>? = nil,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let item = NSMenuItem()
        item.tag = Int(action.rawValue)
        performFindPanelAction(item)
        if let offsets {
            #expect(selectedRange() == NSRange(offsets), sourceLocation: sourceLocation)
        }
    }

    var smokeSession: PrismSession {
        guard let session = fileSession else { preconditionFailure("Missing pane session") }
        return session
    }

    var sessionStatuses: [ProgramStatus] { smokeSession.attention.statuses }

    func waitForText(_ marker: String, for description: String) async throws {
        try await waitFor(description) { self.string.contains(marker) }
    }

    func sendText(_ text: String) {
        #expect(smokeSession.send(Array(text.utf8)))
    }
}

extension ShellProbe {
    static func prism(
        scoped: Bool = true, makeSession: TerminalSessionFactory = startupSession,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> (ShellProbe, PrismSession) {
        let probe = ShellProbe(makeSession: makeSession)
        let session = try #require(probe.session as? PrismSession, sourceLocation: sourceLocation)
        if scoped { _ = session.scoped() }
        return (probe, session)
    }

    func expectEnd(_ expected: End, sourceLocation: SourceLocation = #_sourceLocation) async throws
    {
        try await waitForEnd()
        #expect(endings == [expected], sourceLocation: sourceLocation)
    }
}

extension PrismSession {
    convenience init(_ frame: NSRect = TerminalWindow.defaultContentRect) {
        self.init(frame: frame)
    }

    static func child() -> PrismSession { PrismSession().scoped() }

    func deliver(_ text: String) async {
        receive(text)
        await drainTerminalCallbacks()
    }

    @discardableResult
    func launch(_ plan: ShellLaunchPlan, until marker: String, for description: String)
        async throws -> PrismTerminalView
    {
        launch(plan)
        let view = terminal
        try await view.waitForText(marker, for: description)
        return view
    }

    nonisolated func receive(_ output: String) {
        dataReceived(slice: Array(output.utf8)[...])
    }

    @discardableResult
    func sendText(_ input: String) -> Bool { send(Array(input.utf8)) }
}

extension TerminalSession {
    func runShell(_ script: String) { launch(shellFixture(script)) }
}

extension TerminalWindowTests {
    func rawReader(_ description: String = "the reader's final line feed") async throws
        -> (PrismSession, PrismTerminalView, URL)
    {
        let home = try temporaryHome()
        let session = PrismSession.child()
        session.launch(rawInputReader(in: home))
        let view = session.terminal
        try await waitFor(description) { session.machine.cursor?.row == 1 }
        return (session, view, home.appendingPathComponent("bytes"))
    }

    func hostedPrism(
        _ script: String, until marker: String, for description: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async throws -> PrismTerminalView {
        let app = AppFixture(shellFixture(script), makeSession: startupSession).scoped()
        let view = try #require(
            app.delegate.controllers.first?.prism, sourceLocation: sourceLocation)
        try await view.waitForText(marker, for: description)
        return view
    }
}

@MainActor
func prismKey(
    _ key: String, base: String? = nil, code: Int, flags: NSEvent.ModifierFlags = [],
    window: NSWindow? = nil
) throws -> NSEvent {
    try #require(
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
            windowNumber: window?.windowNumber ?? 0, context: nil, characters: key,
            charactersIgnoringModifiers: base ?? key, isARepeat: false, keyCode: UInt16(code)))
}

extension TerminalWindowTests {
    func focusedPrismWindow(_ width: CGFloat, _ height: CGFloat) throws
        -> (PrismTerminalView, NSWindow)
    {
        let view = PrismTerminalView(width, height)
        return (view, try focusedPrismWindow(for: view))
    }

    @discardableResult
    func focusedPrismWindow(for view: PrismTerminalView) throws -> NSWindow {
        let window = NSWindow(
            contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        _ = window.scoped()
        try #require(window.makeFirstResponder(view))
        try #require(window.firstResponder === view)
        return window
    }
}
