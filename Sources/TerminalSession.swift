// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

typealias TerminalSessionFactory = @MainActor (NSRect) -> any TerminalSession

enum TerminalSessionEvent {
    case exited(Int32?)
    case launchFailed
    case titleChanged(String)
    case directoryReported
    case programStatusesChanged
    case backgroundChanged
    case bell
}

@MainActor
protocol TerminalSession: AnyObject {
    var view: NSView { get }
    var minimumViewportSize: CGSize { get }
    var backgroundColor: NSColor { get }
    var isRunning: Bool { get }
    var outputDrainTimedOut: Bool { get }
    var canLaunch: Bool { get }
    var isClosed: Bool { get }
    var hasScrollableHistory: Bool { get }
    var supportsSemanticHistory: Bool { get }
    var isScrolledBack: Bool { get }
    var hasTextSelection: Bool { get }
    var canUseSelectionForFind: Bool { get }
    var optionAsMetaKey: Bool { get set }
    var isActivePane: (@MainActor () -> Bool)? { get set }
    var attentionEpisodes: [TerminalTabIndicator: UInt64] { get }
    // Publish programStatusesChanged after updating attentionEpisodes.
    var onEvent: ((TerminalSessionEvent) -> Void)? { get set }
    var onNotification: ((TerminalNotificationMessage) -> Void)? { get set }

    func installAppearance(theme: TerminalTheme)
    func applyTheme(_ theme: TerminalTheme)
    func applyFont(_ font: NSFont)
    func find(_ sender: NSMenuItem)
    func prepareFileInsertion() -> TerminalFileInsertion?
    func clearScrollback()
    func scrollbackExportData() -> Data
    func zoomText(_ zoom: TerminalTextZoom)
    func performHistoryAction(_ action: TerminalHistoryAction)
    func launch(_ plan: ShellLaunchPlan)
    func setKeyboardFocus(_ focused: Bool)
    // Each pane launches once. Natural exit leaves its contents available until close.
    @discardableResult func close() -> TerminalChildReaped?
    func directorySample() -> ShellDirectorySample
    func foregroundActivity() -> TerminalForeground
    func closeActivity() -> TerminalCloseActivity

    var selectionIsActive: Bool { get }
    func captureReading(_ scope: TerminalReadingScope, byteLimit: Int) -> TerminalReadingCapture

    /// Capture alongside the reading. The excerpt can outlive its source.
    func selectionEvidence() -> TerminalSelectionEvidence?
    func selectedReference() -> String?
    /// Only explicit activation may present a pending terminal frame.
    func watchSelectedReference() -> @MainActor (_ activating: Bool) -> Bool

    /// Observe just the next admitted action after a checked paste. Only
    /// report whether it was Return. The action itself stays with the PTY.
    var afterDraft: (@MainActor (Bool) -> Void)? { get set }

    /// A non-shell foreground generation, independent of individual keystrokes.
    func watchDraftJob() -> (@MainActor () -> Bool)?
    func withDraftFocus<T>(_ action: () -> T) -> T
    func draftIssue(for text: String) -> DraftInsertionIssue?

    /// Bind the menu action to the current recipient. Only an explicit user
    /// action may invoke the returned function. Success means input was admitted.
    func prepareSharedInsertion() -> (@MainActor (String) -> Bool)?
}

extension TerminalSession {
    var selectionIsActive: Bool { hasTextSelection }
}
