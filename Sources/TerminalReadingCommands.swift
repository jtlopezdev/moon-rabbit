// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// Optional capability. Sampling the terminal is the adapter's responsibility.
@MainActor
protocol TerminalReadingSource: TerminalSession {
    var selectionIsActive: Bool { get }
    func captureReading(_ scope: TerminalReadingScope, byteLimit: Int) -> TerminalReadingCapture
}

enum TerminalReadingScope {
    case viewport, selection

    var title: String { self == .viewport ? "Kept Visible Text" : "Kept Selection" }
    var action: TerminalRuntimeLog.Action { self == .viewport ? .keepVisibleText : .keepSelection }
}

enum TerminalReadingCapture: Equatable {
    case retained(String)
    case unavailable, empty, exceedsLimit

    func outcome(for scope: TerminalReadingScope) -> TerminalRuntimeLog.Outcome {
        switch self {
        case .retained: .retained
        case .unavailable: scope == .selection ? .noSelection : .unavailable
        case .empty: scope == .selection ? .emptySelection : .emptyViewport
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
        case #selector(keepSelection(_:)): return readingSource?.session.selectionIsActive == true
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

    @objc func keepVisibleText(_ sender: NSMenuItem) { keep(.viewport) }
    @objc func keepSelection(_ sender: NSMenuItem) { keep(.selection) }

    private func keep(_ scope: TerminalReadingScope) {
        guard let activity = copyActivity else { return }
        let result: (NSWindow, TerminalReadingCapture)? = activity.runtime.measure(scope.action) {
            guard let source = readingSource else { return (nil, .staleTarget) }
            let value = source.session.captureReading(scope, byteLimit: 1_048_576)
            return ((source.window, value), value.outcome(for: scope))
        }
        guard let (window, capture) = result else { return }
        present(capture, scope: scope, from: window, activity: activity)
    }

    private func present(
        _ capture: TerminalReadingCapture, scope: TerminalReadingScope, from window: NSWindow,
        activity: TerminalCopyActivity
    ) {
        switch capture {
        case .retained(let text):
            readers.present(
                TerminalReadingWindow(
                    text: text, log: activity.runtime, pasteboard: activity.pasteboard,
                    title: scope.title))
        case .empty, .unavailable:
            let reason =
                scope == .selection
                ? "There’s no selected text to keep." : "There’s no visible text to keep."
            explainReadingFailure(scope, reason: reason, in: window)
        case .exceedsLimit:
            let reason =
                scope == .selection
                ? "The selection exceeds 1 MiB. Select less text."
                : "The visible text exceeds 1 MiB. Try a smaller window."
            explainReadingFailure(scope, reason: reason, in: window)
        }
    }

    private func explainReadingFailure(
        _ scope: TerminalReadingScope, reason: String, in window: NSWindow
    ) {
        let alert = NSAlert()
        alert.messageText =
            scope == .selection ? "Couldn’t Keep Selection" : "Couldn’t Keep Visible Text"
        alert.informativeText = reason
        alert.addButton(withTitle: "OK")
        alert.beginSheet(for: window, escapeResponse: .alertFirstButtonReturn) { _ in }
    }
}
