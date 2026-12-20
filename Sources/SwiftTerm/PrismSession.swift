// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import MoonPrism

import class SwiftTerm.LocalProcess
import protocol SwiftTerm.LocalProcessDelegate
import enum SwiftTerm.LocalProcessError

/// AppKit supplies geometry and keyboard events. LocalProcess owns the PTY
/// only. A single Moon Prism continuation interprets every byte in both directions.
@MainActor
final class PrismSession: TerminalSession {
    let terminal: PrismTerminalView
    private(set) var machine: LiveSession
    private let parentEnvironment: [String: String]
    private var awaitingExit = false
    var alternate: Bool { machine.alternate }
    var sound: () -> Void = { NSSound.beep() }
    lazy var clipboard = PrismClipboard(session: self)
    lazy var links = PrismLinks(session: self)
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

    init(frame: NSRect, parentEnvironment: [String: String] = ProcessInfo.processInfo.environment) {
        self.parentEnvironment = parentEnvironment
        terminal = PrismTerminalView(frame: frame)
        guard let size = LiveSize(columns: terminal.columns, rows: terminal.rows) else {
            preconditionFailure("The view must constrain its terminal geometry")
        }
        machine = LiveSession(size: size, historyLimit: 20_000)
        terminal.fileSession = self
        terminal.findDocument = { [weak self] in
            guard let self, !isClosed else { return nil }
            return PrismFindDocument(
                rows: machine.textRows(), first: machine.historyCount - machine.scrolledBack,
                height: machine.rows)
        }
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
            inheriting: parentEnvironment, overriding: plan.environment)
        process.startProcess(
            executable: plan.executable, args: plan.arguments, environment: environment,
            execName: plan.argumentZero, currentDirectory: plan.directory,
            fallbackDirectory: plan.fallbackDirectory)
        render()
    }

    func closeActivity() -> TerminalCloseActivity { process.closeActivity(login: login) }

    @discardableResult
    func close() -> TerminalChildReaped? {
        let started = machine.phase == .running
        guard machine.close() else { return nil }
        awaitingExit = started
        stopDelivery()
        terminal.onScroll = nil
        terminal.onResize = nil
        return process.terminateWithEscalation().map { child in
            { @Sendable in child.isComplete }
        }
    }

    private func stopDelivery() {
        output.stop()
        writer.close()
        clipboard.deactivate()
        links.deactivate()
        terminal.filePromises.removeAll()
        login = nil
        targets.invalidate()
        terminal.onInput = nil
        terminal.onPaste = nil
        attention.stop()
    }

    private func finish(_ reason: LiveEnd) {
        if awaitingExit {
            awaitingExit = false
            if case .exited(let code) = reason { onEvent?(.exited(code)) }
            return
        }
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
    @discardableResult
    func send(_ bytes: [UInt8]) -> Bool {
        guard isRunning else { return false }
        var next = machine
        guard case .input(let input) = next.input(bytes), enqueue(input) else { return false }
        let wasScrolled = isScrolledBack
        machine = next
        targets.invalidate()
        attention.acknowledge()
        if wasScrolled && !isClosed { render() }
        return true
    }

    @discardableResult
    private func enqueue(_ bytes: [UInt8]) -> Bool {
        guard writer.enqueue(bytes) else {
            NSSound.beep()
            return false
        }
        return true
    }

    private func accept(_ slice: ArraySlice<UInt8>, origin: PrismOutput.Origin) {
        guard machine.phase == .running else { return }
        let effects = machine.receive(slice)
        var rang = false
        for effect in effects where !isClosed {
            if case .bell = effect {
                if rang { continue }
                rang = true
            }
            deliver(effect, origin: origin)
        }
        if !isClosed { render() }
    }

    private func deliver(_ effect: LiveEffect, origin: PrismOutput.Origin) {
        switch effect {
        case .input: break  // Only proposed by input(), never by receive().
        case .reply(let bytes): enqueue(bytes)
        case .bell:
            sound()
            onEvent?(.bell)
        case .title(let title): publish(title: title, job: origin.job)
        case .report(let packet): report(packet, origin: origin)
        }
    }

    private func publish(title: String, job: TerminalForegroundJob?) {
        onEvent?(.titleChanged(title))
        if !isClosed { attention.receive(title: title, job: job) }
    }

    private func report(_ packet: LiveReport, origin: PrismOutput.Origin) {
        switch packet {
        case .text(52, let text):
            clipboard.receive(text, origin: origin) { [weak self] bytes in self?.enqueue(bytes) }
        case .text(7501, let text): attention.receive(status: text, job: origin.job)
        case .text(133, _): attention.clearActive()
        case .text(let code, let text): notifications.receive(code: code, payload: Array(text.utf8))
        case .kittyNotification(let bytes): notifications.receive(code: 99, payload: bytes)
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
            machine.viewport().map { $0.map(PrismViewCell.init) }, cursor: machine.cursor,
            joins: machine.viewportJoins)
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
        output.receive(slice) { [weak self] in self?.accept($0[...], origin: $1) }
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
