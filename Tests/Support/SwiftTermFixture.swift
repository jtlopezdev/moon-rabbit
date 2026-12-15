import AppKit
import Darwin
import SwiftTerm
import Testing

@testable import MoonRabbit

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
