// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

/// Capture alongside a selection reading, before leaving the main actor.
/// The reading remains available even when its source is no longer current.
@MainActor
protocol TerminalEvidenceSource: TerminalReadingSource {
    func selectionEvidence() -> TerminalSelectionEvidence?
    func selectedReference() -> String?
    /// Only explicit activation may present a pending terminal frame.
    func watchSelectedReference() -> @MainActor (_ activating: Bool) -> Bool
}

/// The source owns the checks and original selection coordinates. No window
/// or session should be kept alive by an excerpt.
@MainActor
struct TerminalSelectionEvidence {
    private let current: @MainActor () -> Bool
    private let restore: @MainActor () -> Bool

    init(current: @escaping @MainActor () -> Bool, restore: @escaping @MainActor () -> Bool) {
        self.current = current
        self.restore = restore
    }

    var isCurrent: Bool { current() }

    @discardableResult
    func reveal() -> Bool {
        // Changing a selection can synchronously run AppKit observers.
        isCurrent && restore() && isCurrent
    }
}
