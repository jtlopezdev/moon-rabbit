// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import MoonPrism
import Synchronization

import class SwiftTerm.LocalProcess
import protocol SwiftTerm.LocalProcessDelegate
import enum SwiftTerm.LocalProcessError

/// AppKit supplies geometry and keyboard events. LocalProcess owns the PTY
/// only. A single Moon Prism continuation interprets every byte in both directions.
@MainActor
final class PrismSession: TerminalSession {
    let terminal: PrismTerminalView
    // Find, hit testing and reading use the last presented value.
    private(set) var machine: LiveSession
    private nonisolated let live: Mutex<PrismState>
    private(set) var outputDrainTimedOut = false
    private let parentEnvironment: [String: String]
    private var awaitingExit = false
    var sound: () -> Void = { NSSound.beep() }
    lazy var clipboard = PrismClipboard(session: self)
    lazy var links = PrismLinks(session: self)
    private var login: TerminalLoginShell?
    private(set) lazy var process = LocalProcess(delegate: self)
    nonisolated let output = PrismOutput()
    lazy var writer = PrismWriter(process: process) { [weak self] in
        if self?.isRunning == true { NSSound.beep() }
    }
    lazy var targets = TerminalInputTargets(foregroundJob: process.makeForegroundJobReader())
    lazy var notifications = TerminalNotificationReports { [weak self] message in
        guard let self, !isClosed else { return }
        onNotification?(message)
    }

    var onEvent: ((TerminalSessionEvent) -> Void)?
    var onNotification: ((TerminalNotificationMessage) -> Void)?
    var isActivePane: (@MainActor () -> Bool)?
    var bracketedPaste: Bool { live.withLock { $0.machine.bracketedPaste } }
    var liveRevision: UInt64 { live.withLock { $0.revision } }
    let attention = PrismAttention()

    init(frame: NSRect, parentEnvironment: [String: String] = ProcessInfo.processInfo.environment) {
        self.parentEnvironment = parentEnvironment
        terminal = PrismTerminalView(frame: frame)
        guard let size = LiveSize(columns: terminal.columns, rows: terminal.rows) else {
            preconditionFailure("The view must constrain its terminal geometry")
        }
        machine = LiveSession(size: size, historyLimit: 20_000)
        live = Mutex(PrismState(machine: machine))
        connectView()
    }

    func launch(_ plan: ShellLaunchPlan) {
        guard canLaunch else { return }
        let writer = self.writer
        machine = live.withLock { state in
            state.writer = writer
            _ = state.machine.start()
            return state.machine
        }
        if plan.arguments.isEmpty { login = TerminalLoginShell(executable: plan.executable) }
        output.start(login: login, read: process.makeForegroundJobReader()) { [weak self] in
            self?.deliver($0)
        }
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
        guard !isClosed else { return nil }
        awaitingExit = machine.phase == .running
        machine = live.withLock { state in
            _ = state.machine.close()
            return state.machine
        }
        stopDelivery()
        terminal.onScroll = nil
        terminal.onResize = nil
        return process.terminateWithEscalation().map { child in
            { @Sendable in child.isComplete }
        }
    }

    private func stopDelivery() {
        output.close()
        writer.close()
        login = nil
        disconnectView()
    }

    private func finish(_ reason: LiveEnd, timedOut: Bool = false) {
        if awaitingExit {
            awaitingExit = false
            if case .exited(let code) = reason { onEvent?(.exited(code)) }
            return
        }
        guard live.withLock({ $0.machine.end(reason) }) else { return }
        outputDrainTimedOut = timedOut
        machine = live.withLock { $0.machine }
        stopDelivery()
        render()
        switch reason {
        case .exited(let code): onEvent?(.exited(code))
        case .launchFailed: onEvent?(.launchFailed)
        }
    }
}

extension PrismSession {
    func admit(_ input: PrismInput, bracketed: Bool?, idleOnly: Bool) -> Bool {
        live.withLock { $0.input(input, bracketed: bracketed, idleOnly: idleOnly) }
    }

    func resize(columns: Int, rows: Int) {
        let size = LiveSize(columns: columns, rows: rows)
        guard let size, size != machine.size else { return }
        let child = isRunning ? process : nil
        let changed = live.withLock { state in
            var request = size.window
            guard child?.updateWindowSize(&request) != false else { return false }
            return state.machine.resize(size)
        }
        if changed { render() }
    }

    func render(viewportMoved: Bool = false) {
        guard !isClosed else { return }
        if viewportMoved { terminal.selectedReferenceWatch = nil }
        let revision: UInt64
        (machine, revision) = live.withLock { state in
            state.revision &+= 1
            return (state.machine, state.revision)
        }
        terminal.show(
            machine.viewport().map { $0.map(PrismViewCell.init) }, cursor: machine.cursor,
            joins: machine.viewportJoins, revision: revision)
    }

    func scroll(by lines: Int, wheel: (column: Int, row: Int)? = nil) {
        // Decide routing and admit input together, even if drawing trails the child.
        let reported = live.withLock { state -> Bool? in
            if let wheel,
                let bytes = state.machine.wheelReport(
                    lines: lines, column: wheel.column, row: wheel.row)
            {
                return state.input(.bytes(bytes), bracketed: nil, idleOnly: false)
            }
            state.machine.scroll(by: lines)
            return nil
        }
        switch reported {
        case nil: render(viewportMoved: true)
        case true: writer.drain()
        case false: NSSound.beep()
        }
    }

    func clearScrollback() {
        live.withLock { $0.machine.clearHistory() }
        render(viewportMoved: true)
    }
}

// The process calls data and termination in order on its serial queue.
// Rendering can lag. Queue the ending behind every admitted host effect.
extension PrismSession: LocalProcessDelegate {
    nonisolated func getWindowSize() -> winsize {
        MainActor.assumeIsolated { machine.size.window }
    }

    nonisolated func dataReceived(slice: ArraySlice<UInt8>) {
        output.receive(slice, consume: consume)
        output.invalidate { [weak self] in self?.render() }
    }

    private nonisolated func consume(_ bytes: ArraySlice<UInt8>, origin: PrismOutput.Origin)
        -> [PrismRecord]
    {
        let (effects, writer) = live.withLock { ($0.receive(bytes, origin: origin), $0.writer) }
        writer?.drain()
        return effects
    }

    nonisolated func processTerminated(_ source: LocalProcess, exitCode: Int32?) {
        let timedOut = source.outputDrainTimedOut
        output.afterDelivery { [weak self] in
            self?.finish(.exited(exitCode), timedOut: timedOut)
        }
    }

    nonisolated func processFailedToStart(_ source: LocalProcess, error: LocalProcessError) {
        output.afterDelivery { [weak self] in self?.finish(.launchFailed) }
    }
}

extension LiveSize {
    fileprivate var window: winsize {
        winsize(ws_row: UInt16(rows), ws_col: UInt16(columns), ws_xpixel: 0, ws_ypixel: 0)
    }
}

/// Every input, resize and output step has one linearization point. No call
/// to AppKit, waiting for space or submission to the PTY inside this lock.
private struct PrismState {
    var machine: LiveSession
    var writer: PrismWriter?
    var revision: UInt64 = 0

    mutating func input(_ input: PrismInput, bracketed: Bool?, idleOnly: Bool) -> Bool {
        if let bracketed, bracketed != machine.bracketedPaste { return false }
        guard !idleOnly || machine.scrolledBack == 0 else { return false }
        let bytes = input.encoded(application: machine.applicationCursor)
        guard machine.phase == .running, let writer else { return false }
        guard writer.admit(bytes, idleOnly: idleOnly) else { return false }
        _ = machine.input(bytes)
        return true
    }

    mutating func receive(_ bytes: ArraySlice<UInt8>, origin: PrismOutput.Origin) -> [PrismRecord] {
        revision &+= 1
        var rang = false
        return machine.receive(bytes).compactMap { effect in
            if case .reply(let bytes) = effect {
                return writer?.admit(bytes) == true ? nil : .event(.refused)
            }
            if case .bell = effect {
                guard !rang else { return nil }
                rang = true
            }
            return PrismRecord(effect, origin: origin)
        }
    }
}

typealias PrismEffect = LiveEffect
typealias PrismReport = LiveReport
