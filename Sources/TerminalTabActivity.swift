import AppKit

@MainActor
final class TerminalTabActivity {
    private let window: TerminalWindow
    private let panes: @MainActor () -> [TerminalPane]
    private var hasUnreadOutput = false
    private var selectionObservation: NSKeyValueObservation?

    init(window: TerminalWindow, panes: @escaping @MainActor () -> [TerminalPane]) {
        self.window = window
        self.panes = panes
        selectionObservation = window.observe(\.tabGroup?.selectedWindow) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.synchronize() }
        }
    }

    func synchronize() {
        let selected = window.tabGroup?.selectedWindow
        let background = selected != nil && selected !== window
        if !background { hasUnreadOutput = false }
        let markUnread: @MainActor () -> Void = { [weak self] in
            self?.hasUnreadOutput = true
            self?.synchronize()
        }
        for pane in panes() {
            pane.session.watchForOutput(background && !hasUnreadOutput ? markUnread : nil)
        }
        updateIndicator()
    }

    func updateIndicator() {
        window.setTabIndicator(
            terminalTabIndicator(
                needsInput: panes().contains(where: \.needsInput), hasUnreadOutput: hasUnreadOutput)
        )
    }
}
