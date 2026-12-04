import AppKit
import Darwin
import SwiftTerm

@testable import MoonRabbit

@MainActor
extension TerminalWindowController {
    convenience init() {
        self.init(session: SwiftTermSession(frame: TerminalWindow.defaultContentRect))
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
