import AppKit
import Darwin
import SwiftTerm

@testable import MoonRabbit

@MainActor
extension LocalProcessTerminalView {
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
