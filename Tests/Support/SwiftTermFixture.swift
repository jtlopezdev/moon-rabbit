import AppKit
import Darwin
import SwiftTerm
import Testing

@testable import MoonRabbit

@MainActor
extension LocalProcessTerminalView {
    func dragSelection(
        from start: NSPoint, to end: NSPoint, modifiers: NSEvent.ModifierFlags = []
    ) throws {
        let window = try #require(self.window)
        let events: [(NSEvent.EventType, NSPoint, (NSEvent) -> Void)] = [
            (.leftMouseDown, start, mouseDown),
            (.leftMouseDragged, end, mouseDragged),
            (.leftMouseUp, end, mouseUp),
        ]
        for (type, point, handle) in events {
            let event = try #require(
                NSEvent.mouseEvent(
                    with: type, location: convert(point, to: nil), modifierFlags: modifiers,
                    timestamp: 0, windowNumber: window.windowNumber, context: nil,
                    eventNumber: 0, clickCount: 1, pressure: 0))
            handle(event)
        }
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
