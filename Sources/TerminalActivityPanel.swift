// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// Both the display and export use the same snapshot, even if another window logs an event.
struct TerminalActivityReport {
    let events: [TerminalRuntimeLog.Event]

    var tsv: String {
        let rows = events.map {
            "\($0.sequence)\t\($0.action.rawValue)\t\($0.outcome.rawValue)\t\($0.microseconds)"
        }
        return (["sequence\taction\toutcome\tduration_us"] + rows).joined(separator: "\n")
    }

    var display: String {
        guard !events.isEmpty else { return "No recorded events." }
        let groups = Dictionary(grouping: events) { $0.action.rawValue }
        let summary = groups.sorted { $0.key < $1.key }.map { action, group in
            let times = group.map(\.microseconds).sorted()
            // Nearest-rank percentiles. Each group has at least one action.
            return [
                action, String(times.count), String(times[(times.count - 1) / 2]),
                String(times[(95 * times.count - 1) / 100]),
            ]
        }
        let recent = events.reversed().map {
            [String($0.sequence), $0.action.rawValue, $0.outcome.rawValue, String($0.microseconds)]
        }
        return table([["Action", "Count", "p50 µs", "p95 µs"]] + summary)
            + "\n\n" + table([["Order", "Action", "Outcome", "Time µs"]] + recent)
    }

    private func table(_ rows: [[String]]) -> String {
        let widths = rows[0].indices.map { column in
            rows.reduce(0) { max($0, $1[column].count) }
        }
        return rows.map { row in
            row.enumerated().map { column, cell in
                guard column != row.count - 1 else { return cell }
                return cell.padding(toLength: widths[column], withPad: " ", startingAt: 0)
            }.joined(separator: "   ")
        }.joined(separator: "\n")
    }
}

@MainActor
final class TerminalActivityPanel {
    private let log: TerminalRuntimeLog
    private let pasteboard: NSPasteboard
    private var sheet: ActivitySheet?

    init(log: TerminalRuntimeLog, pasteboard: NSPasteboard = .general) {
        self.log = log
        self.pasteboard = pasteboard
    }

    var isPresenting: Bool { sheet != nil }

    func present(in window: NSWindow) {
        guard !isPresenting, window.canPresentSheet else { return }
        let paused = log.isPaused
        let panel = ActivitySheet(
            report: TerminalActivityReport(events: log.events),
            paused: paused, pasteboard: pasteboard)
        sheet = panel
        window.beginSheet(panel) { [weak self, log] response in
            self?.sheet?.orderOut(nil)
            self?.sheet = nil
            switch response {
            case .alertSecondButtonReturn: log.isPaused = !paused
            case .alertThirdButtonReturn: log.clear()
            default: break
            }
        }
    }
}

final class ActivitySheet: NSPanel, NSTextViewDelegate {
    private let finish: @MainActor (NSWindow, NSApplication.ModalResponse) -> Void
    private let report: TerminalActivityReport
    private let pasteboard: NSPasteboard
    private let feedback = NSTextField(labelWithString: "Snapshot of recent actions · Newest first")

    init(
        report: TerminalActivityReport, paused: Bool, pasteboard: NSPasteboard,
        finish: @escaping @MainActor (NSWindow, NSApplication.ModalResponse) -> Void = {
            sheet, response in sheet.sheetParent?.endSheet(sheet, returnCode: response)
        }
    ) {
        self.finish = finish
        self.report = report
        self.pasteboard = pasteboard
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 610, height: 450),
            styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isRestorable = false
        titleVisibility = .hidden
        title = "Engine Activity"
        contentMinSize = NSSize(width: 550, height: 390)
        contentView = layoutContent(paused: paused)
    }

    private func layoutContent(paused: Bool) -> NSStackView {
        let heading = NSTextField(labelWithString: title)
        heading.font = .boldSystemFont(ofSize: 17)
        let detail = NSTextField(
            wrappingLabelWithString: """
                Recording is \(paused ? "paused" : "on"). This Mac keeps up to \(TerminalRuntimeLog.capacity) events with their order, action, outcome and duration. The log excludes input, paths, terminal text and clipboard contents.

                Pausing also pauses Copy totals. Clearing events keeps those totals.
                """)
        for label in [heading, detail, feedback] {
            label.textColor = .textColor
            label.backgroundColor = .windowBackgroundColor
            label.drawsBackground = true
        }
        let scroll = makeReport()
        let controls = makeControls(paused: paused)
        let stack = NSStackView(views: [heading, detail, scroll, feedback, controls])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 18, right: 20)
        for view in [detail, scroll, controls] {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40).isActive = true
        }
        return stack
    }

    private func makeReport() -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.borderType = .bezelBorder
        guard let text = scroll.documentView as? NSTextView else { return scroll }
        text.isEditable = false
        text.isSelectable = true
        text.isRichText = false
        text.delegate = self
        text.textContainerInset = NSSize(width: 6, height: 8)
        text.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        text.setAccessibilityLabel("Engine activity snapshot")
        text.string = report.display
        text.setSelectedRange(NSRange(location: 0, length: 0))
        initialFirstResponder = text
        return scroll
    }

    private func makeControls(paused: Bool) -> NSStackView {
        let copy = NSButton(title: "Copy Events", target: self, action: #selector(copyEvents))
        copy.toolTip = "Copy the displayed events in completion order as tab-separated text."
        copy.isEnabled = !report.events.isEmpty
        let pause = NSButton(
            title: paused ? "Resume Recording" : "Pause Recording", target: self,
            action: #selector(toggleRecording))
        let clear = NSButton(title: "Clear Events", target: self, action: #selector(clearEvents))
        clear.hasDestructiveAction = true
        let done = NSButton(title: "Done", target: self, action: #selector(cancelOperation(_:)))
        done.keyEquivalent = "\r"
        defaultButtonCell = done.cell as? NSButtonCell
        return NSStackView(views: [pause, clear, NSView(), copy, done])
    }

    @objc private func toggleRecording() {
        finish(self, .alertSecondButtonReturn)
    }

    @objc private func clearEvents() {
        finish(self, .alertThirdButtonReturn)
    }

    override func cancelOperation(_ sender: Any?) {
        finish(self, .cancel)
    }

    @objc private func copyEvents() {
        pasteboard.clearContents()
        let accepted = pasteboard.setString(report.tsv, forType: .string)
        feedback.stringValue =
            accepted
            ? "Events copied as tab-separated text."
            : "Copy failed. The clipboard may be empty."
        announceTerminalStatus(in: self, message: feedback.stringValue)
    }

    func textView(_ textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.cancelOperation(_:)):
            cancelOperation(textView)
            return true
        default: return false
        }
    }
}
