import Darwin
import SwiftTerm

@testable import MoonRabbit

extension AppFixture {
    init(_ plan: ShellLaunchPlan, board: NSPasteboard) {
        self.init(plan) { SwiftTermSession(frame: $0, clipboardPasteboard: board) }
    }

    init(_ plan: ShellLaunchPlan, home: URL) {
        self.init(plan) { SwiftTermSession(frame: $0, parentEnvironment: ["HOME": home.path]) }
    }

    static func clipboard(
        _ plan: ShellLaunchPlan, board: NSPasteboard = .general, isTarget: Bool = true
    ) -> AppFixture {
        AppFixture(plan) {
            SwiftTermSession(
                frame: $0, clipboardPasteboard: board, isClipboardTarget: { _ in isTarget })
        }
    }
}

@MainActor
func openCopyTerminal(_ script: String, at location: SourceLocation = #_sourceLocation) throws
    -> (AppFixture, LocalProcessTerminalView, NSPasteboard)
{
    let board = privatePasteboard()
    let (app, terminal) = try AppFixture(shellFixture(script), board: board)
        .openTerminal(sourceLocation: location)
    return (app, terminal, board)
}

@MainActor
func runShellProbe(_ plan: ShellLaunchPlan, parentEnvironment: [String: String]) async throws {
    let probe = ShellProbe(makeSession: {
        SwiftTermSession(frame: $0, parentEnvironment: parentEnvironment)
    })
    defer { probe.session.close() }
    probe.session.launch(plan)
    try await probe.waitForEnd()
    guard probe.endings == [.exited(0)] else {
        throw WaitFailure.shellExited(String(describing: probe.endings))
    }
}

@MainActor
extension LocalProcessTerminalView {
    var transcript: String { String(decoding: getBufferAsData(), as: UTF8.self) }
    var visibleLines: [String] { visibleRowsText(0..<terminalDimensions.rows) }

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
        send(txt: line + "\n")
        try await waitFor(
            "response to \(String(reflecting: line)) at \(sourceLocation)", until: condition)
    }

    func dragSelection<Result>(
        from start: NSPoint, to end: NSPoint, modifiers: NSEvent.ModifierFlags = [],
        whileDragging: () throws -> Result = {}
    ) throws -> Result {
        let window = try #require(self.window)
        func event(_ type: NSEvent.EventType, at point: NSPoint) throws -> NSEvent {
            try #require(
                NSEvent.mouseEvent(
                    with: type, location: convert(point, to: nil), modifierFlags: modifiers,
                    timestamp: 0, windowNumber: window.windowNumber, context: nil,
                    eventNumber: 0, clickCount: 1, pressure: 0))
        }
        let release = try event(.leftMouseUp, at: end)
        mouseDown(with: try event(.leftMouseDown, at: start))
        defer { mouseUp(with: release) }
        mouseDragged(with: try event(.leftMouseDragged, at: end))
        return try whileDragging()
    }

    var sessionStatuses: [ProgramStatus] {
        guard let session = processDelegate as? SwiftTermSession else {
            preconditionFailure("Integration fixture requires an attached Moon Rabbit session")
        }
        return session.programStatuses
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
            session: SwiftTermSession(frame: TerminalWindow.defaultContentRect),
            isUnoccluded: isUnoccluded)
    }

    var terminal: LocalProcessTerminalView {
        guard let terminal = terminalView as? LocalProcessTerminalView else {
            preconditionFailure("Integration fixture requires SwiftTerm")
        }
        return terminal
    }

    func simulateLaunchFailure() {
        terminal.processDelegate?.processFailedToStart(source: terminal, error: .forkFailed(EAGAIN))
    }

    func simulateTerminalTitle(_ title: String) {
        terminal.processDelegate?.setTerminalTitle(source: terminal, title: title)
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
