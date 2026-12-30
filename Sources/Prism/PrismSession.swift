// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import MoonPrism
import Synchronization

/// AppKit supplies geometry and keyboard events. The host owns the PTY.
/// A single Moon Prism continuation interprets every byte in both directions.
@MainActor
final class PrismSession: TerminalSession {
    let terminal: PrismTerminalView
    // Hit testing and reading use the last presented value. Find samples intake.
    private(set) var machine: LiveSession
    private nonisolated let live: Mutex<PrismState>
    private(set) var outputDrainTimedOut = false
    private let parentEnvironment: [String: String]
    private var awaitingExit = false
    var sound: () -> Void = { NSSound.beep() }
    lazy var clipboard = PrismClipboard(session: self)
    lazy var links = PrismLinks(session: self)
    private var login: TerminalLoginShell?
    let process = TerminalProcess()
    nonisolated let output = PrismOutput()
    lazy var writer = PrismWriter(
        failed: { [weak self] in
            DispatchQueue.main.async {
                if self?.isRunning == true { NSSound.beep() }
            }
        }, submit: process.write)
    lazy var targets = TerminalInputTargets(foregroundJob: process.makeForegroundJobReader())
    lazy var notifications = TerminalNotificationReports { [weak self] message in
        guard let self, !isClosed else { return }
        onNotification?(message)
    }

    var onEvent: ((TerminalSessionEvent) -> Void)?
    var inputRevision: UInt64 = 0
    var afterDraft: (@MainActor (Bool) -> Void)?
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

    deinit { _ = process.terminate() }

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
        process.start(
            plan, environment: environment, size: machine.size.window,
            receive: { [weak self] in self?.dataReceived(slice: $0) },
            finish: { [weak self] in self?.processEnded($0) })
        render()
    }

    func closeActivity() -> TerminalCloseActivity {
        process.foregroundSample().closeActivity(login: login)
    }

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
        terminal.onWheel = nil
        terminal.onResize = nil
        return process.terminate()
    }

    private func stopDelivery() {
        afterDraft = nil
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
        terminal.liveFind?.cancel()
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
        present(live.withLock { $0.frame() }, viewportMoved: viewportMoved)
    }

    private func present(_ frame: PrismFrame, viewportMoved: Bool) {
        if viewportMoved { terminal.selectedReferenceWatch = nil }
        machine = frame.machine
        terminal.show(
            machine.viewport().map { $0.map(PrismViewCell.init) }, cursor: machine.cursor,
            joins: machine.viewportJoins, revision: frame.revision)
    }

    func scroll(by lines: Int) {
        terminal.liveFind?.cancel()
        live.withLock { $0.machine.scroll(by: lines) }
        render(viewportMoved: true)
    }

    @discardableResult
    func wheel(_ sample: PrismWheelSample) -> PrismWheelReceipt {
        let receipt = live.withLock { $0.wheel(sample) }
        switch receipt.step.action {
        case .scroll:
            terminal.liveFind?.cancel()
            render(viewportMoved: true)
        case .report where receipt.admitted:
            terminal.liveFind?.cancel()
            drainInput(key: nil)
        case .report: sound()
        case nil: break
        }
        return receipt
    }

    func clearScrollback() {
        terminal.liveFind?.cancel()
        live.withLock { $0.machine.clearHistory() }
        render(viewportMoved: true)
    }
}

extension PrismSession {
    func sampleForFind() -> (LiveSession, UInt64) {
        live.withLock { ($0.machine, $0.mutation) }
    }

    func commitFind(_ sampled: UInt64, scroll: Int, retrying: Bool)
        -> TerminalFindAdmission?
    {
        guard !isClosed else { return nil }
        let displayed = terminal.displayedRevision
        let (decision, frame) = live.withLock {
            $0.acceptFind(sampled, scroll: scroll, retrying: retrying, displayed: displayed)
        }
        guard let frame else { return decision }
        // Do not resample. A later PTY read owns its own pending draw.
        present(frame, viewportMoved: scroll != 0)
        return terminal.displayedRevision == frame.revision && !isClosed ? decision : nil
    }
}

// The process calls data and termination in order on its serial queue.
// Rendering can lag. Queue the ending behind every admitted host effect.
extension PrismSession {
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

    private nonisolated func processEnded(_ end: TerminalProcess.End) {
        output.afterDelivery { [weak self] in
            switch end {
            case .exited(let code, let timedOut): self?.finish(.exited(code), timedOut: timedOut)
            case .launchFailed: self?.finish(.launchFailed)
            }
        }
    }
}

extension LiveSize {
    fileprivate var window: winsize {
        winsize(ws_row: UInt16(rows), ws_col: UInt16(columns), ws_xpixel: 0, ws_ypixel: 0)
    }
}

typealias PrismMachine = LiveSession
typealias PrismFrame = (machine: PrismMachine, revision: UInt64)
typealias PrismWheelSample = LiveWheelSample
typealias PrismEffect = LiveEffect
typealias PrismReport = LiveReport

struct PrismWheelReceipt {
    let step: LiveWheelStep
    let admitted: Bool
    var observation: LiveObservation { .trackpad(step.sample, admitted: admitted) }
}
