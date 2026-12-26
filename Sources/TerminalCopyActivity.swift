// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
final class TerminalCopyActivity {
    enum Outcome: String, CaseIterable {
        case writeAccepted, noSelection, emptySelection, writeFailed

        var key: String { "copyActivity.\(rawValue)" }
    }

    let runtime: TerminalRuntimeLog
    let panel: TerminalActivityPanel
    let pasteboard: NSPasteboard
    private let defaults: UserDefaults
    private weak var sheet: NSWindow?

    init(defaults: UserDefaults, pasteboard: NSPasteboard = .general, initiallyPaused: Bool = false)
    {
        self.pasteboard = pasteboard
        runtime = TerminalRuntimeLog(defaults: defaults, initiallyPaused: initiallyPaused)
        panel = TerminalActivityPanel(log: runtime, pasteboard: pasteboard)
        self.defaults = defaults
    }

    var isPaused: Bool {
        get { runtime.isPaused }
        set { runtime.isPaused = newValue }
    }

    func count(_ outcome: Outcome) -> Int {
        max(0, defaults.integer(forKey: outcome.key))
    }

    func record(_ outcome: Outcome) {
        guard !isPaused else { return }
        let previous = count(outcome)
        guard previous < Int.max else { return }
        defaults.set(previous + 1, forKey: outcome.key)
    }

    func reset() {
        for outcome in Outcome.allCases { defaults.removeObject(forKey: outcome.key) }
    }
}

extension TerminalCopyActivity {
    var isPresenting: Bool { sheet?.sheetParent != nil }

    func present(
        in window: NSWindow, using presenter: TerminalAlertPresenter = presentTerminalAlert
    ) {
        let alert = NSAlert()
        let paused = isPaused
        alert.messageText = paused ? "Counting is paused" : "Counting is on"
        alert.informativeText = """
            Live terminal Copy totals as of opening this sheet. Pausing also pauses Engine Activity. Reset Counts keeps its recent events.

            Writes accepted  \(count(.writeAccepted))
            No selection  \(count(.noSelection))
            Empty selection  \(count(.emptySelection))
            Writes failed  \(count(.writeFailed))
            """
        alert.addButton(withTitle: "Done")
        alert.addButton(withTitle: paused ? "Resume Counting" : "Pause Counting")
        alert.addButton(withTitle: "Reset Counts").hasDestructiveAction = true
        sheet = alert.window
        presenter(alert, window, .alertFirstButtonReturn) {
            [weak self] response in
            switch response {
            case .alertSecondButtonReturn: self?.isPaused = !paused
            case .alertThirdButtonReturn: self?.reset()
            default: break
            }
        }
    }
}

extension TerminalApplicationDelegate {
    var copyActivityWindow: NSWindow? {
        guard isRunning, pendingClosePrompt == nil, let copyActivity,
            !copyActivity.isPresenting, !copyActivity.panel.isPresenting,
            let window = focusedReader?.hostWindow ?? activeController?.window,
            window.canPresentSheet
        else { return nil }
        return window
    }

    @objc func showEngineActivity(_ sender: Any?) {
        guard let window = copyActivityWindow else { return }
        copyActivity?.panel.present(in: window)
    }

    @objc func showCopyActivity(_ sender: Any?) {
        guard let window = copyActivityWindow else { return }
        copyActivity?.present(in: window)
    }
}
