// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import MoonPrism

@testable import MoonRabbit

extension PrismSession {
    convenience init(
        frame: NSRect, clipboardPasteboard: NSPasteboard,
        isClipboardTarget: @escaping @MainActor (NSWindow) -> Bool = { $0.isKeyWindow }
    ) {
        self.init(frame: frame)
        terminal.clipboard = clipboardPasteboard
        clipboard = PrismClipboard(session: self, isTargetWindow: isClipboardTarget)
    }
}

extension AppFixture {
    init(_ plan: ShellLaunchPlan, board: NSPasteboard) {
        self.init(plan) { PrismSession(frame: $0, clipboardPasteboard: board) }
    }

    init(_ plan: ShellLaunchPlan, home: URL) {
        self.init(plan) { PrismSession(frame: $0, parentEnvironment: ["HOME": home.path]) }
    }

    static func clipboard(
        _ plan: ShellLaunchPlan, board: NSPasteboard = privatePasteboard(), isTarget: Bool = true
    ) -> AppFixture {
        AppFixture(plan) {
            PrismSession(
                frame: $0, clipboardPasteboard: board, isClipboardTarget: { _ in isTarget })
        }
    }
}

@MainActor
func openCopyTerminal(_ script: String, at location: SourceLocation = #_sourceLocation) throws
    -> (AppFixture, PrismTerminalView, NSPasteboard)
{
    let board = privatePasteboard()
    let (app, terminal) = try AppFixture(shellFixture(script), board: board)
        .openTerminal(sourceLocation: location)
    return (app, terminal, board)
}

@MainActor
func runShellProbe(_ plan: ShellLaunchPlan, parentEnvironment: [String: String]) async throws {
    let probe = ShellProbe(makeSession: {
        PrismSession(frame: $0, parentEnvironment: parentEnvironment)
    })
    defer { probe.session.close() }
    probe.session.launch(plan)
    try await probe.waitForEnd()
    guard probe.endings == [.exited(0)] else {
        throw WaitFailure.shellExited(String(describing: probe.endings))
    }
}

@MainActor
extension PrismTerminalView {
    var session: PrismSession { smokeSession }
    var process: TerminalProcess { session.process }
    var transcript: String { session.machine.export() }
    var terminalDimensions: (cols: Int, rows: Int) { (columns, rows) }
    var visibleLines: [String] { string.components(separatedBy: "\n") }

    func visibleRowsText(_ range: Range<Int>) -> [String] {
        let lines = visibleLines
        return Array(lines[range.clamped(to: lines.indices)])
    }

    func send(txt: String) { session.send(Array(txt.utf8)) }

    /// Inject bytes at the production intake boundary, then publish the frame synchronously.
    func feed(text: String) {
        session.dataReceived(slice: Array(text.utf8)[...])
        session.render()
    }

    func expectVisibleLine(_ text: String, sourceLocation: SourceLocation = #_sourceLocation)
        async throws
    {
        try await waitFor("visible line \(String(reflecting: text)) at \(sourceLocation)") {
            visibleLines.contains(text)
        }
    }

    /// A single write followed by live observations. Retrying only reads the result.
    func sendLine(
        _ line: String, until condition: @autoclosure () -> Bool,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        try #require(session.send(Array((line + "\n").utf8)), sourceLocation: sourceLocation)
        try await waitFor(
            "response to \(String(reflecting: line)) at \(sourceLocation)", until: condition)
    }

}

@MainActor
extension TerminalWindowController {
    convenience init(
        isUnoccluded: @escaping @MainActor (NSWindow) -> Bool = {
            $0.occlusionState.contains(.visible)
        }
    ) {
        self.init(
            session: PrismSession(frame: TerminalWindow.defaultContentRect),
            isUnoccluded: isUnoccluded)
    }

    var terminal: PrismTerminalView { prism }

    func simulateLaunchFailure() {
        activePane.session.onEvent?(.launchFailed)
    }

    func simulateTerminalTitle(_ title: String) {
        activePane.session.onEvent?(.titleChanged(title))
    }
}

func shellFixture(_ script: String) -> ShellLaunchPlan {
    ShellLaunchPlan(
        executable: "/bin/sh", arguments: ["-c", script], argumentZero: "sh",
        directory: "/private/tmp")
}

@MainActor
final class ShellProbe {
    enum End: Equatable {
        case exited(Int32?)
        case launchFailed
    }

    let session: any TerminalSession
    private(set) var endings: [End] = []

    init(
        makeSession: TerminalSessionFactory,
        onEnd: @escaping @MainActor (any TerminalSession) -> Void = { _ in }
    ) {
        session = makeSession(TerminalWindow.defaultContentRect)
        session.onEvent = { [weak self] event in
            guard let self else { return }
            switch event {
            case .exited(let code): endings.append(.exited(code))
            case .launchFailed: endings.append(.launchFailed)
            default: return
            }
            onEnd(session)
        }
    }

    func waitForEnd() async throws {
        try await waitFor("the shell probe to finish") { !self.endings.isEmpty }
        await drainTerminalCallbacks()
    }
}

extension ShellLaunchPlan {
    static var waitingForInput: Self { shellFixture("IFS= read -r line") }
    static var emptyScript: Self { shellFixture("") }

    /// Run the exact printf arguments, including escapes, before blocking on stdin.
    static func prompt(_ arguments: String) -> Self {
        shellFixture("printf \(arguments); IFS= read -r line")
    }
}
