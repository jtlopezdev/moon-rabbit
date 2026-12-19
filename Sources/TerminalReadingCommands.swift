// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// Optional capability. Sampling the terminal is the adapter's responsibility.
@MainActor
protocol TerminalReadingSource: TerminalSession {
    func captureVisibleText(byteLimit: Int) -> TerminalViewportCapture
}

enum TerminalViewportCapture: Equatable {
    case retained(String)
    case unavailable, empty, exceedsLimit

    var outcome: TerminalRuntimeLog.Outcome {
        switch self {
        case .retained: .retained
        case .unavailable: .unavailable
        case .empty: .emptyViewport
        case .exceedsLimit: .exceedsLimit
        }
    }
}

/// The reader's lifetime is independent of the pane, its job and its scrollback.
@MainActor
final class TerminalReadingWindows: NSObject, NSWindowDelegate {
    private(set) var windows: [TerminalReadingWindow] = []

    func present(_ reader: TerminalReadingWindow) {
        windows.append(reader)
        reader.delegate = self
        reader.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let reader = notification.object as? TerminalReadingWindow else { return }
        windows.removeAll { $0 === reader }
    }
}

extension TerminalApplicationDelegate {
    var focusedReader: TerminalReadingWindow? {
        guard let reader = windowSelection().key as? TerminalReadingWindow,
            reader.attachedSheet == nil
        else { return nil }
        return reader
    }

    private var readingSource: (window: NSWindow, session: any TerminalReadingSource)? {
        let selection = windowSelection()
        guard isRunning, pendingClosePrompt == nil, copyActivity != nil,
            let key = selection.key, key.canPresentSheet,
            let controller = activeController(in: selection), key === controller.window,
            let session = controller.focusedCommandSession as? any TerminalReadingSource
        else { return nil }
        return (key, session)
    }

    func validateReadingCommand(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(keepVisibleText(_:)): return readingSource != nil
        case #selector(findInTerminal(_:)):
            return focusedReader != nil || activeController?.canPerformPaneCommands == true
        default: return nil
        }
    }

    func liveFindAction(_ item: NSMenuItem) -> TerminalRuntimeLog.Action? {
        switch item.tag {
        case Int(NSFindPanelAction.next.rawValue): .findNext
        case Int(NSFindPanelAction.previous.rawValue): .findPrevious
        default: nil
        }
    }

    @objc func keepVisibleText(_ sender: NSMenuItem) {
        guard let activity = copyActivity else { return }
        let result: (NSWindow, TerminalViewportCapture)? = activity.runtime.measure(
            .keepVisibleText
        ) {
            guard let source = readingSource else { return (nil, .staleTarget) }
            let value = source.session.captureVisibleText(byteLimit: 1_048_576)
            return ((source.window, value), value.outcome)
        }
        guard let (window, capture) = result else { return }
        present(capture, from: window, activity: activity)
    }

    private func present(
        _ capture: TerminalViewportCapture, from window: NSWindow, activity: TerminalCopyActivity
    ) {
        switch capture {
        case .retained(let text):
            readers.present(
                TerminalReadingWindow(
                    text: text, log: activity.runtime, pasteboard: activity.pasteboard))
        case .empty, .unavailable:
            explainReadingFailure("There’s no visible text to keep.", in: window)
        case .exceedsLimit:
            explainReadingFailure(
                "The visible text exceeds 1 MiB. Try a smaller window.", in: window)
        }
    }

    private func explainReadingFailure(_ reason: String, in window: NSWindow) {
        let alert = NSAlert()
        alert.messageText = "Couldn’t Keep Visible Text"
        alert.informativeText = reason
        alert.addButton(withTitle: "OK")
        alert.beginSheet(for: window, escapeResponse: .alertFirstButtonReturn) { _ in }
    }
}
