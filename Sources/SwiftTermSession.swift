import AppKit
import Darwin
import SwiftTerm

enum TerminalSessionEvent {
    case exited(Int32?)
    case launchFailed
    case titleChanged(String)
    case programStatusesChanged
    case backgroundChanged(NSColor)
}

@MainActor
protocol TerminalSession: AnyObject {
    var view: NSView { get }
    var isRunning: Bool { get }
    var canLaunch: Bool { get }
    var isClosed: Bool { get }
    var agentStatuses: [AgentStatus] { get }
    // Publish programStatusesChanged after updating agentStatuses.
    var onEvent: ((TerminalSessionEvent) -> Void)? { get set }

    func installAppearance(theme: TerminalTheme)
    func applyTheme(_ theme: TerminalTheme)
    // Arms once for child output. Passing nil cancels even a delivery queued on the main actor.
    func watchForOutput(_ onOutput: (@MainActor () -> Void)?)
    func find(_ sender: NSMenuItem)
    func zoomText(_ zoom: TerminalTextZoom)
    func performHistoryAction(_ action: TerminalHistoryAction)
    func launch(_ plan: ShellLaunchPlan)
    // Explicit close is permanent. A child exiting on its own leaves the session reusable.
    func close()
    func shellDirectory() -> String?
    func foregroundActivity() -> TerminalForeground
}

@MainActor
final class SwiftTermSession: TerminalSession, LocalProcessTerminalViewDelegate {
    private let terminal: SystemAppearanceTerminalView
    private let childEnvironment: [String]
    private let clipboard: TerminalClipboard
    private let agentAttention: TerminalAgentAttention
    private let outputObservation: TerminalOutputObservation
    private var backgroundObservation: NSKeyValueObservation?
    private(set) var isClosed = false
    var onEvent: ((TerminalSessionEvent) -> Void)?

    var view: NSView { terminal }
    var isRunning: Bool { terminal.process.running }
    var canLaunch: Bool { !isClosed && !isRunning && !terminal.process.windingDown }
    var agentStatuses: [AgentStatus] {
        terminal.programStatusRecords.map(AgentStatus.init)
    }

    init(
        frame: NSRect, parentEnvironment: [String: String] = ProcessInfo.processInfo.environment,
        clipboardPasteboard: NSPasteboard = .general,
        isClipboardTarget: @escaping @MainActor (NSWindow) -> Bool = { $0.isKeyWindow }
    ) {
        let options = TerminalOptions(scrollback: 20_000, ansi256PaletteStrategy: .xterm)
        childEnvironment = ShellEnvironment.entries(
            inheriting: parentEnvironment, terminalName: options.termName)
        let size = CGFloat(TerminalTextZoom.defaultSize)
        terminal = SystemAppearanceTerminalView(
            frame: frame, font: .monospacedSystemFont(ofSize: size, weight: .regular),
            options: options)
        terminal.optionAsMetaSide = .left
        terminal.optionAsMetaKeyForFunctionalKeys = true
        clipboard = TerminalClipboard(
            terminal: terminal, pasteboard: clipboardPasteboard, isTargetWindow: isClipboardTarget)
        agentAttention = TerminalAgentAttention(terminal: terminal)
        outputObservation = TerminalOutputObservation(setHook: terminal.setProcessOutputHandler)
        terminal.processDelegate = self
    }

    func installAppearance(theme: TerminalTheme) {
        applyTheme(theme)
        backgroundObservation = terminal.layer?.observe(\.backgroundColor) { [weak self] _, _ in
            Task { @MainActor in self?.reportBackground() }
        }
    }

    func applyTheme(_ theme: TerminalTheme) {
        terminal.applyTheme(theme)
        reportBackground()
    }

    func watchForOutput(_ onOutput: (@MainActor () -> Void)?) {
        guard !isClosed else { return }
        outputObservation.watch(onOutput)
    }

    private func reportBackground() {
        let color =
            terminal.layer?.backgroundColor.flatMap(NSColor.init(cgColor:))
            ?? terminal.nativeBackgroundColor
        onEvent?(.backgroundChanged(color))
    }

    func find(_ sender: NSMenuItem) {
        terminal.performFindPanelAction(sender)
    }

    func zoomText(_ zoom: TerminalTextZoom) {
        let current = Int(terminal.font.pointSize)
        let size = zoom.size(after: current)
        guard size != current else { return }
        terminal.font = .monospacedSystemFont(ofSize: CGFloat(size), weight: .regular)
    }

    func performHistoryAction(_ action: TerminalHistoryAction) {
        switch action {
        case .previousPrompt:
            if let row = terminal.previousSemanticPromptRow() { terminal.scrollTo(row: row) }
        case .nextPrompt:
            if let row = terminal.nextSemanticPromptRow() { terminal.scrollTo(row: row) }
        case .selectLastCommandOutput:
            terminal.selectSemanticCommandOutput()
        }
    }

    func launch(_ plan: ShellLaunchPlan) {
        guard canLaunch else { return }
        clipboard.activate()
        terminal.startProcess(
            executable: plan.executable, args: plan.arguments, environment: childEnvironment,
            execName: plan.argumentZero, currentDirectory: plan.directory)
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        outputObservation.watch(nil)
        clipboard.deactivate()
        agentAttention.stop()
        terminal.terminate()
        terminal.updateUiClosed()
    }

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        clipboard.deactivate()
        agentAttention.stop()
        onEvent?(.exited(exitCode))
    }

    func processFailedToStart(source: TerminalView, error: LocalProcessError) {
        clipboard.deactivate()
        onEvent?(.launchFailed)
    }

    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        onEvent?(.titleChanged(title))
    }

    func programStatusChanged(source: TerminalView, records: [TerminalProgramStatus]) {
        if !isClosed { agentAttention.watch(records) }
        onEvent?(.programStatusesChanged)
    }

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {
        // SwiftTerm has already updated the PTY.
    }

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    func foregroundActivity() -> TerminalForeground {
        guard let process = terminal.process, process.running else { return .inactive }
        let shell = process.shellPid
        guard shell > 0 else { return .unknown }
        let shellGroup = getpgid(shell)
        let terminalGroup = process.foregroundProcessGroup()
        guard process.running else { return .inactive }
        guard process.shellPid == shell else { return .unknown }
        return TerminalClosePolicy.foreground(shellGroup: shellGroup, terminalGroup: terminalGroup)
    }

    func shellDirectory() -> String? {
        // The local shell can change directory even when it doesn't report OSC 7.
        let pid = terminal.process.shellPid
        guard pid > 0 else { return nil }
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        return withUnsafeBytes(of: info.pvi_cdir.vip_path) { bytes in
            String(bytes: bytes.prefix { $0 != 0 }, encoding: .utf8)
        }
    }
}

@MainActor
private final class SystemAppearanceTerminalView: LocalProcessTerminalView {
    private var theme: TerminalTheme?

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshAppearance()
    }

    func applyTheme(_ theme: TerminalTheme) {
        guard self.theme != theme else { return }
        self.theme = theme
        refreshAppearance()
    }

    private func refreshAppearance() {
        guard let theme else { return }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            setHostDefaultColors(
                foreground: theme.foregroundColor, background: theme.backgroundColor)
        }
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        updateColorScheme(isDark ? .dark : .light)
    }
}
