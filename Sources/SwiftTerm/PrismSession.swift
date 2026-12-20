// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    import AppKit
    import MoonPrism
    import SwiftTerm

    /// AppKit supplies geometry and keyboard events. LocalProcess owns the PTY
    /// only. A single Moon Prism continuation interprets every byte in both directions.
    @MainActor
    final class PrismSession: TerminalSession {
        let terminal: PrismTerminalView
        private var machine: LiveSession
        private var login: TerminalLoginShell?
        private(set) lazy var process = LocalProcess(delegate: self)
        private nonisolated let output = PrismOutput()
        private lazy var writer = PrismWriter(process: process, failed: { NSSound.beep() })
        lazy var targets = TerminalInputTargets(foregroundJob: process.makeForegroundJobReader())
        private lazy var notifications = TerminalNotificationReports { [weak self] message in
            guard let self, !isClosed else { return }
            onNotification?(message)
        }

        var onEvent: ((TerminalSessionEvent) -> Void)?
        var onNotification: ((TerminalNotificationMessage) -> Void)?
        var isActivePane: (@MainActor () -> Bool)?
        var canLaunch: Bool { machine.phase == .ready }
        var isClosed: Bool { machine.phase == .closed }
        var isRunning: Bool { machine.phase == .running && process.running }
        var hasScrollableHistory: Bool { machine.historyCount > 0 }
        var isScrolledBack: Bool { machine.scrolledBack > 0 }
        var bracketedPaste: Bool { machine.bracketedPaste }
        let attention = PrismAttention()
        var attentionEpisodes: [TerminalTabIndicator: UInt64] { attention.episodes.current }

        init(frame: NSRect) {
            terminal = PrismTerminalView(frame: frame)
            guard let size = LiveSize(columns: terminal.columns, rows: terminal.rows) else {
                preconditionFailure("The view must constrain its terminal geometry")
            }
            machine = LiveSession(size: size)
            terminal.canCopy = { [weak self] in self?.isClosed == false }
            terminal.onResize = { [weak self] in self?.resize(columns: $0, rows: $1) }
            terminal.onScroll = { [weak self] in self?.scroll(by: $0) }
            terminal.onInput = { [weak self] in self?.send($0) }
            attention.changed = { [weak self] in self?.onEvent?(.programStatusesChanged) }
        }

        func launch(_ plan: ShellLaunchPlan) {
            guard machine.start() else { return }
            if plan.arguments.isEmpty { login = TerminalLoginShell(executable: plan.executable) }
            output.start(login: login, read: process.makeForegroundJobReader())
            terminal.onPaste = { [weak self] in self?.paste($0) }
            let environment = ShellEnvironment.entries(
                inheriting: ProcessInfo.processInfo.environment, overriding: plan.environment)
            process.startProcess(
                executable: plan.executable, args: plan.arguments, environment: environment,
                execName: plan.argumentZero, currentDirectory: plan.directory,
                fallbackDirectory: plan.fallbackDirectory)
            render()
        }

        func closeActivity() -> TerminalCloseActivity { process.closeActivity(login: login) }

        @discardableResult
        func close() -> TerminalChildReaped? {
            guard machine.close() else { return nil }
            stopDelivery()
            terminal.onScroll = nil
            terminal.onResize = nil
            return process.terminateWithEscalation().map { child in
                { @Sendable in child.isComplete }
            }
        }

        private func stopDelivery() {
            writer.close()
            login = nil
            targets.invalidate()
            terminal.onInput = nil
            terminal.onPaste = nil
            attention.stop()
        }

        private func finish(_ reason: LiveEnd) {
            guard machine.end(reason) else { return }
            stopDelivery()
            render()
            switch reason {
            case .exited(let code): onEvent?(.exited(code))
            case .launchFailed: onEvent?(.launchFailed)
            }
        }
    }

    extension PrismSession {
        func send(_ bytes: [UInt8]) {
            guard isRunning else { return }
            var next = machine
            guard case .input(let input) = next.input(bytes), enqueue(input) else { return }
            let wasScrolled = isScrolledBack
            machine = next
            targets.invalidate()
            attention.acknowledge()
            if wasScrolled && !isClosed { render() }
        }

        @discardableResult
        private func enqueue(_ bytes: [UInt8]) -> Bool {
            guard writer.enqueue(bytes) else {
                NSSound.beep()
                return false
            }
            return true
        }

        private func accept(_ slice: ArraySlice<UInt8>, job: TerminalForegroundJob?) {
            guard machine.phase == .running else { return }
            let effects = machine.receive(slice)
            for effect in effects where !isClosed { deliver(effect, job: job) }
            if !isClosed { render() }
        }

        private func deliver(_ effect: LiveEffect, job: TerminalForegroundJob?) {
            switch effect {
            case .input: break  // Only proposed by input(), never by receive().
            case .reply(let bytes): enqueue(bytes)
            case .bell: onEvent?(.bell)
            case .title(let title): publish(title: title, job: job)
            case .report(let code, let text): report(code: code, text: text, job: job)
            }
        }

        private func publish(title: String, job: TerminalForegroundJob?) {
            onEvent?(.titleChanged(title))
            if !isClosed { attention.receive(title: title, job: job) }
        }

        private func report(code: Int, text: String, job: TerminalForegroundJob?) {
            if code == 7501 {
                attention.receive(status: text, job: job)
            } else if code == 133 {
                attention.clearActive()
            } else {
                notifications.receive(code: code, payload: Array(text.utf8))
            }
        }

        private func resize(columns: Int, rows: Int) {
            guard let size = LiveSize(columns: columns, rows: rows), size != machine.size else {
                return
            }
            if isRunning {
                var request = size.window
                guard process.updateWindowSize(&request) else { return }
            }
            if machine.resize(size) { render() }
        }

        private func render() {
            terminal.applicationCursor = machine.applicationCursor
            terminal.show(
                machine.viewport().map { $0.map(PrismViewCell.init) }, cursor: machine.cursor)
        }

        func scroll(by lines: Int) {
            machine.scroll(by: lines)
            render()
        }

        func clearScrollback() {
            machine.clearHistory()
            render()
        }

        func scrollbackExportData() -> Data { Data(machine.export().utf8) }

        func captureReading(_ scope: TerminalReadingScope, byteLimit: Int) -> TerminalReadingCapture
        {
            guard !isClosed else { return .unavailable }
            let sample =
                scope == .selection
                ? Reading.capture(terminal.selectedPlainText, byteLimit: byteLimit)
                : machine.captureViewport(byteLimit: byteLimit)
            return sample.terminalCapture
        }
    }

    // Only the launch-time size request is synchronous on the main actor.
    // LocalProcess calls the rest in order on its private serial queue with
    // its locks released. Bound outstanding batches there so a busy UI can
    // absorb a final burst without tying every read to a redraw. The PTY's
    // drain deadline still applies under sustained backpressure.
    extension PrismSession: LocalProcessDelegate {
        nonisolated func getWindowSize() -> winsize {
            MainActor.assumeIsolated { machine.size.window }
        }

        nonisolated func dataReceived(slice: ArraySlice<UInt8>) {
            output.receive(slice) { [weak self] in self?.accept($0[...], job: $1) }
        }

        nonisolated func processTerminated(_ source: LocalProcess, exitCode: Int32?) {
            DispatchQueue.main.async { [weak self] in self?.finish(.exited(exitCode)) }
        }

        nonisolated func processFailedToStart(_ source: LocalProcess, error: LocalProcessError) {
            DispatchQueue.main.async { [weak self] in self?.finish(.launchFailed) }
        }
    }

    extension LiveSize {
        fileprivate var window: winsize {
            winsize(ws_row: UInt16(rows), ws_col: UInt16(columns), ws_xpixel: 0, ws_ypixel: 0)
        }
    }

    extension PrismViewCell {
        fileprivate init(_ cell: LiveCell) {
            let style = cell.style
            let mask = cell.width == 2 ? "  " : " "
            self.init(
                text: style.concealed ? mask : cell.text, width: cell.width,
                foreground: style.foreground.map(PrismViewColor.init),
                background: style.background.map(PrismViewColor.init),
                bold: style.bold, italic: style.italic, underline: style.underline,
                inverse: style.inverse)
        }
    }

    extension PrismViewColor {
        fileprivate init(_ color: LiveColor) {
            switch color {
            case .indexed(let index): self = .indexed(index)
            case .rgb(let red, let green, let blue): self = .rgb(red, green, blue)
            }
        }
    }
#endif
