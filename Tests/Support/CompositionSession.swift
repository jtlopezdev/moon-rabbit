// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

@MainActor
final class CompositionSessions {
    private(set) var created: [CompositionSession] = []
    private let directory: String?

    init(directory: String? = nil) {
        self.directory = directory
    }

    func make(_ frame: NSRect) -> any TerminalSession {
        let session = CompositionSession(frame: frame)
        session.directory = directory
        created.append(session)
        return session
    }
}

@MainActor
final class CompositionSession: TerminalSession {
    var viewport: TerminalReadingCapture = .unavailable
    private(set) var requestedLimits: [Int] = []

    var selectedText: TerminalReadingCapture = .unavailable

    func captureReading(_ scope: TerminalReadingScope, byteLimit: Int) -> TerminalReadingCapture {
        requestedLimits.append(byteLimit)
        return scope == .selection ? selectedText : viewport
    }

    private var episodes = AttentionEpisodes()
    let view: NSView
    let minimumViewportSize = CGSize.zero
    private(set) var launchPlan: ShellLaunchPlan?
    private(set) var launchCalls = 0
    private var didExit = false
    private var output = Data()
    var outputDrainTimedOut = false
    private(set) var isClosed = false
    private(set) var closeCalls = 0
    var optionAsMetaKey = true
    var isActivePane: (@MainActor () -> Bool)?
    var hasScrollableHistory = false
    var supportsSemanticHistory = true
    private(set) var historyActions: [TerminalHistoryAction] = []
    var isScrolledBack = false
    var hasTextSelection = false
    var canUseSelectionForFind: Bool { hasTextSelection }
    var latestProgramStatuses: [ProgramStatus] = [] {
        didSet { episodes = episodes.observing(latestProgramStatuses) }
    }
    private(set) var attentionSnapshotReads = 0
    var statusesAfterNextRead: [ProgramStatus]?
    private(set) var directoryReads = 0
    var afterDraft: (@MainActor (Bool) -> Void)?
    var onEvent: ((TerminalSessionEvent) -> Void)?
    var onNotification: ((TerminalNotificationMessage) -> Void)?
    var childReaped: TerminalChildReaped = { true }
    var directory: String?
    var launchDirectory: String?
    var backgroundColor = NSColor.windowBackgroundColor

    var attentionEpisodes: [TerminalTabIndicator: UInt64] {
        attentionSnapshotReads += 1
        let snapshot = episodes.current
        if let statusesAfterNextRead {
            self.statusesAfterNextRead = nil
            latestProgramStatuses = statusesAfterNextRead
        }
        return isClosed ? [:] : snapshot
    }

    var isRunning: Bool { launchPlan != nil && !isClosed && !didExit }
    var canLaunch: Bool { launchPlan == nil && !isClosed }

    init(frame: NSRect) {
        view = CompositionTerminalView(frame: frame)
    }

    func installAppearance(theme: TerminalTheme) {}
    func setKeyboardFocus(_ focused: Bool) {}
    func applyTheme(_ theme: TerminalTheme) {}
    func changeBackground(to color: NSColor) {
        backgroundColor = color
        onEvent?(.backgroundChanged)
    }
    func find(_ sender: NSMenuItem) {}
    func prepareFileInsertion() -> TerminalFileInsertion? { nil }
    func clearScrollback() {}
    func scrollbackExportData() -> Data { output }
    func zoomText(_ zoom: TerminalTextZoom) {}
    func applyFont(_ font: NSFont) {}
    func performHistoryAction(_ action: TerminalHistoryAction) { historyActions.append(action) }

    func launch(_ plan: ShellLaunchPlan) {
        launchCalls += 1
        guard canLaunch else { return }
        launchPlan = plan
    }

    func exit(_ code: Int32?, output: Data = Data()) {
        guard launchPlan != nil, !didExit else { return }
        self.output = output
        didExit = true
        onEvent?(.exited(code))
    }

    @discardableResult
    func close() -> TerminalChildReaped? {
        closeCalls += 1
        guard !isClosed else { return nil }
        let running = isRunning
        isClosed = true
        guard running else { return nil }
        // A delayed child fixture drives exit separately after reaping.
        let reaped = childReaped
        if reaped() { exit(nil) }
        return reaped
    }

    func directorySample() -> ShellDirectorySample {
        directoryReads += 1
        return ShellDirectorySample(
            launch: launchDirectory ?? launchPlan?.directory,
            current: isRunning ? directory : nil, hasChild: isRunning)
    }

    func foregroundActivity() -> TerminalForeground {
        isRunning ? .shell : .inactive
    }

    func closeActivity() -> TerminalCloseActivity {
        TerminalCloseActivity(foreground: foregroundActivity())
    }
}

private final class CompositionTerminalView: NSView {
    override var acceptsFirstResponder: Bool { true }
}

// Composition fixtures have no live reference or draft job.
// Keep these defaults in the test bundle so the app must supply every operation.
extension TerminalSession {
    func selectionEvidence() -> TerminalSelectionEvidence? { nil }
    func selectedReference() -> String? { nil }
    func watchSelectedReference() -> @MainActor (Bool) -> Bool { { _ in false } }
    func watchDraftJob() -> (@MainActor () -> Bool)? { nil }
    func withDraftFocus<T>(_ action: () -> T) -> T { action() }
    func draftIssue(for text: String) -> DraftInsertionIssue? { .disconnected }
    func prepareSharedInsertion() -> (@MainActor (String) -> Bool)? { nil }
}
