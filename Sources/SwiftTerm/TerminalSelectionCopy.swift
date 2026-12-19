// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL || MOON_RABBIT_ACCESSIBILITY_TESTS
    import AppKit
    import MoonPrism

    extension SystemAppearanceTerminalView {
        // SwiftTerm validates the active selection without extracting scrollback.
        // Sample once at dispatch. An exited shell can still have an open document.
        func copySelection(recording activity: TerminalCopyActivity, write: (String) -> Bool) {
            guard let session = processDelegate as? SwiftTermSession,
                session.terminal === self, !session.isClosed
            else { return activity.record(.noSelection) }
            let outcome: TerminalCopyActivity.Outcome
            switch Reading.capture(getSelection(), byteLimit: .max) {
            case .retained(let reading):
                outcome = write(reading.text) ? .writeAccepted : .writeFailed
            case .empty:
                outcome = .emptySelection
            case .unavailable, .exceedsLimit:
                // A Swift string's UTF-8 count fits in Int. No excerpt limit applies to Copy.
                outcome = .noSelection
            }
            activity.record(outcome)
            if outcome != .writeAccepted { explainFailedCopy(outcome) }
        }

        private func explainFailedCopy(_ outcome: TerminalCopyActivity.Outcome) {
            guard let window, window.isKeyWindow, window.firstResponder === self,
                window.canPresentSheet
            else { return }
            let alert = NSAlert()
            if outcome == .writeFailed {
                alert.messageText = "Copy Failed"
                alert.informativeText = "The clipboard may be empty. Try copying again."
            } else {
                alert.messageText = "Nothing Copied"
                alert.informativeText =
                    "The selection has no text to copy. The clipboard is unchanged."
            }
            alert.addButton(withTitle: "OK")
            alert.beginSheet(for: window, escapeResponse: .alertFirstButtonReturn) { _ in }
        }
    }
#endif
