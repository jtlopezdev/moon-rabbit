// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Darwin
import Dispatch
import Synchronization

/// One child per pane. Never publish an unprotected descriptor. The exit source
/// owns reaping, independently of the main actor and the serial output queue.
final class TerminalProcess: Sendable {
    enum End: Equatable, Sendable {
        case launchFailed
        case exited(Int32?, timedOut: Bool)
    }

    typealias Receive = @Sendable (ArraySlice<UInt8>) -> Void
    typealias Finish = @Sendable (End) -> Void

    private struct State {
        var pid: pid_t = 0
        var primary: Int32 = -1
        var launch: TerminalLaunch?
        var terminating = false
        var running = false
        var monitor: DispatchSourceProcess?
        var reader: DispatchSourceRead?
        var writer: DispatchIO?
        var deadline: DispatchTime?
        var timedOut = false
        var sendCount = 0
        var total = 0
    }

    private let state = Mutex(State())
    private let reads = DispatchQueue(label: "MoonRabbit.pty.output")
    private let writes = DispatchQueue(label: "MoonRabbit.pty.input")
    private let drained = DispatchGroup()

    private let drainTimeout: DispatchTimeInterval

    init(drainTimeout: DispatchTimeInterval = .milliseconds(500)) {
        self.drainTimeout = drainTimeout
    }

    var shellPid: pid_t { state.withLock { $0.pid } }
    var running: Bool { state.withLock { $0.running } }

    var sendCount: Int { state.withLock { $0.sendCount } }
    var total: Int { state.withLock { $0.total } }

    @MainActor
    @discardableResult
    func start(
        _ plan: ShellLaunchPlan, environment: [String], size: winsize,
        receive: @escaping Receive, finish: @escaping Finish
    ) -> Bool {
        guard state.withLock({ $0.launch == nil }) else { return false }
        guard let child = TerminalLaunch.start(plan, environment: environment, size: size) else {
            finish(.launchFailed)
            return false
        }
        let descriptor = child.writer
        drained.enter()
        state.withLock { value in
            value.pid = child.pid
            value.launch = child.launch
            value.primary = child.primary
            value.running = true
            // Cleanup runs on the writer queue, even though launch is main-actor isolated.
            value.writer = DispatchIO(type: .stream, fileDescriptor: descriptor, queue: writes) {
                @Sendable _ in close(descriptor)
            }
            value.reader = observeOutput(child.primary, receive: receive)
            value.monitor = observeExit(child.pid, finish: finish)
        }
        return true
    }

    private func observeExit(_ pid: pid_t, finish: @escaping Finish) -> DispatchSourceProcess {
        let monitor = DispatchSource.makeProcessSource(
            identifier: pid, eventMask: .exit, queue: .global(qos: .userInitiated))
        monitor.setEventHandler { [self] in
            let code = reap(pid)
            drained.notify(queue: reads) { [self] in
                let result = state.withLock { value -> End in
                    value.running = false
                    if value.launch?.failed == true { return .launchFailed }
                    return .exited(code, timedOut: value.timedOut)
                }
                finish(result)
            }
        }
        monitor.activate()
        return monitor
    }

    // NOTE_EXIT arrives after termination. Keep waitpid and PID retirement in
    // the same critical section as signaling so escalation cannot hit a reused PID.
    private func reap(_ pid: pid_t) -> Int32? {
        state.withLock { value in
            var status: Int32 = 0
            var waited: pid_t
            repeat { waited = waitpid(pid, &status, 0) } while waited < 0 && errno == EINTR
            value.pid = 0
            value.launch?.sample(exited: true)
            value.monitor?.cancel()
            value.monitor = nil
            value.writer?.close(flags: .stop)
            value.writer = nil
            value.deadline = .now() + drainTimeout
            value.reader?.cancel()
            guard waited == pid, status & 0x7F == 0 else { return nil }
            return (status >> 8) & 0xFF
        }
    }

    func terminate() -> TerminalChildReaped? {
        let sent = state.withLock { value in
            guard value.pid > 0, !value.terminating else { return false }
            value.terminating = true
            kill(value.pid, SIGTERM)
            return true
        }
        guard sent else { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(500)) { [self] in
            state.withLock { value in
                if value.pid > 0 { kill(value.pid, SIGKILL) }
            }
        }
        return { [self] in shellPid == 0 }
    }
}

extension TerminalProcess {
    // The cancellation handler runs behind any in-flight read. Drain only bytes
    // already available after exit. A descendant can keep the slave open.
    private func observeOutput(_ fd: Int32, receive: @escaping Receive) -> DispatchSourceRead {
        let reader = DispatchSource.makeReadSource(fileDescriptor: fd, queue: reads)
        reader.setEventHandler { [self] in
            if readOnce(fd, receive) == .ended { state.withLock { $0.reader?.cancel() } }
        }
        reader.setCancelHandler { [self] in
            let deadline = state.withLock { value in
                value.primary = -1
                value.reader = nil
                return value.deadline
            }
            if let deadline, !drain(fd, until: deadline, receive: receive) {
                state.withLock { $0.timedOut = true }
            }
            close(fd)
            drained.leave()
        }
        reader.activate()
        return reader
    }

    private func drain(_ fd: Int32, until deadline: DispatchTime, receive: Receive) -> Bool {
        while DispatchTime.now() < deadline {
            if readOnce(fd, receive) != .received { return true }
        }
        return false
    }

    private enum Read { case received, idle, ended }

    private func readOnce(_ fd: Int32, _ receive: Receive) -> Read {
        var bytes = [UInt8](repeating: 0, count: 65_536)
        var count: Int
        repeat { count = read(fd, &bytes, bytes.count) } while count < 0 && errno == EINTR
        if count < 0 && errno == EAGAIN { return .idle }
        guard count > 0 else { return .ended }
        receive(bytes.prefix(count))
        return .received
    }

    func write(_ bytes: [UInt8], complete: @escaping @Sendable (Bool) -> Void) {
        let data = bytes.withUnsafeBytes { DispatchData(bytes: $0) }
        let submitted = state.withLock { value in
            guard let writer = value.writer, !value.terminating else { return false }
            value.sendCount &+= 1
            let count = bytes.count
            writer.write(offset: 0, data: data, queue: writes) { [self] done, remaining, error in
                guard done else { return }
                let success = error == 0 && (remaining?.isEmpty ?? true)
                if success { state.withLock { $0.total &+= count } }
                complete(success)
            }
            return true
        }
        if !submitted { complete(false) }
    }

    func updateWindowSize(_ size: inout winsize) -> Bool {
        withTerminal { ioctl($0, TIOCSWINSZ, &size) == 0 } ?? false
    }

    private func withTerminal<T>(_ read: (Int32) -> T) -> T? {
        state.withLock { value in
            guard value.primary >= 0, value.pid > 0 else { return nil }
            return read(value.primary)
        }
    }

    func terminalControlBytesForPaste() -> Set<UInt8>? {
        withTerminal { fd -> Set<UInt8>? in
            var attributes = termios()
            guard tcgetattr(fd, &attributes) == 0 else { return nil }
            let indices = [
                VEOF, VEOL, VEOL2, VERASE, VKILL, VWERASE, VREPRINT, VINTR, VQUIT, VSUSP,
                VDSUSP, VSTART, VSTOP, VLNEXT, VDISCARD, VSTATUS,
            ]
            let disabled = fpathconf(fd, _PC_VDISABLE)
            return withUnsafeBytes(of: attributes.c_cc) { bytes in
                Set(
                    indices.map { bytes[Int($0)] }.filter {
                        $0 != disabled && ((1...31).contains($0) || $0 == 127)
                    })
            }
        } ?? nil
    }

    func foregroundJob() -> TerminalForegroundJob? {
        state.withLock { value in
            guard value.pid > 0, value.primary >= 0 else { return nil }
            let shell = getpgid(value.pid)
            let group = tcgetpgrp(value.primary)
            guard shell > 0, group > 0 else { return nil }
            return TerminalForegroundJob(shellPID: value.pid, shellGroup: shell, group: group)
        }
    }

    func directorySample() -> ShellDirectorySample {
        state.withLock { value in
            value.launch?.sample(exited: value.pid == 0)
            let path = value.launch?.path
            let live = value.pid > 0 && path != nil
            let current =
                live && value.launch?.confirmed == true
                ? ShellDirectorySample.directory(of: value.pid) : nil
            return ShellDirectorySample(launch: path, current: current, hasChild: live)
        }
    }
}
