// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Darwin

/// A launch report is independent of both terminal output and the program's exit status.
/// The parent only samples the nonblocking read end, under the process lock.
struct TerminalLaunch {
    private var reader: Int32
    private let fallback: String?
    private(set) var path: String?
    private(set) var confirmed = false
    private(set) var failed = false

    private init(reader: Int32, plan: ShellLaunchPlan) {
        self.reader = reader
        path = plan.directory
        fallback = plan.fallbackDirectory
    }

    typealias Child = (pid: pid_t, primary: Int32, writer: Int32, launch: TerminalLaunch)

    // Each alias must survive stdio replacement but close at exec. Inject duplication
    // so a failed allocation can be exercised without exhausting the app's descriptors.
    static func start(
        _ plan: ShellLaunchPlan, environment: [String], size: winsize,
        duplicate: (Int32) -> Int32 = { fcntl($0, F_DUPFD_CLOEXEC, 3) }
    ) -> Child? {
        guard let pipe = reportPipe(duplicate) else { return nil }
        defer { close(pipe.writer) }
        guard let terminal = openTerminal(size, duplicate) else {
            close(pipe.reader)
            return nil
        }
        defer { close(terminal.slave) }
        let pid = forkChild(plan, environment, terminal.slave, pipe.writer)
        guard pid > 0 else {
            close(pipe.reader)
            close(terminal.primary)
            close(terminal.writer)
            return nil
        }
        return (
            pid, terminal.primary, terminal.writer, TerminalLaunch(reader: pipe.reader, plan: plan)
        )
    }

    // Reserve both directions before the child can run any startup files.
    private static func openTerminal(_ size: winsize, _ duplicate: (Int32) -> Int32)
        -> (primary: Int32, slave: Int32, writer: Int32)?
    {
        var initial = size
        var primary: Int32 = -1
        var slave: Int32 = -1
        guard openpty(&primary, &slave, nil, nil, &initial) == 0 else { return nil }
        let writer = prepare(primary) ? duplicate(primary) : -1
        guard writer >= 0 else {
            close(primary)
            close(slave)
            return nil
        }
        return (primary, slave, writer)
    }

    private static func prepare(_ primary: Int32) -> Bool {
        fcntl(primary, F_SETFD, FD_CLOEXEC) == 0 && fcntl(primary, F_SETFL, O_NONBLOCK) == 0
    }

    private static func reportPipe(_ duplicate: (Int32) -> Int32) -> (reader: Int32, writer: Int32)?
    {
        var pair: [Int32] = [-1, -1]
        guard pipe(&pair) == 0 else { return nil }
        defer {
            close(pair[0])
            close(pair[1])
        }
        // The terminal takes over 0...2 even if the parent started without stdio.
        guard fcntl(pair[0], F_SETFL, O_NONBLOCK) == 0 else { return nil }
        let reader = duplicate(pair[0])
        guard reader >= 0 else { return nil }
        let writer = duplicate(pair[1])
        guard writer >= 0 else {
            close(reader)
            return nil
        }
        return (reader, writer)
    }

    private static func forkChild(
        _ plan: ShellLaunchPlan, _ environment: [String], _ slave: Int32, _ report: Int32
    ) -> pid_t {
        let strings = [plan.executable, plan.directory, plan.fallbackDirectory ?? ""]
        let arguments = [plan.argumentZero] + plan.arguments
        guard !(strings + arguments + environment).contains(where: { $0.utf8.contains(0) })
        else { return -1 }
        var argv = arguments.map { strdup($0) }
        var env = environment.map { strdup($0) }
        defer {
            for string in argv { free(string) }
            for string in env { free(string) }
        }
        guard !argv.contains(nil), !env.contains(nil) else { return -1 }
        argv.append(nil)
        env.append(nil)
        return MRSpawnTerminal(
            slave, report, plan.directory, plan.fallbackDirectory, plan.executable,
            &argv, &env)
    }

    mutating func sample(exited: Bool) {
        guard reader >= 0 else { return }
        var byte: UInt8 = 0
        while true {
            let count = read(reader, &byte, 1)
            if count == 1 {
                record(byte)
                continue
            }
            if count < 0 && errno == EINTR { continue }
            if count < 0 && errno == EAGAIN && !exited { return }
            close(reader)
            reader = -1
            path = confirmed ? path : nil
            return
        }
    }

    private mutating func record(_ byte: UInt8) {
        switch Int(byte) {
        case MRRequestedDirectory: confirmed = true
        case MRFallbackDirectory:
            confirmed = true
            path = fallback
        default:
            failed = true
            path = nil
        }
    }
}
