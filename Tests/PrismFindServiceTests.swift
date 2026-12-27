// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    /// An independent latency sample. Inject output and request a keystroke
    /// one millisecond after dispatching a full scan. Do not gate on a clock.
    @Test
    func measureInputAndDrawWhileFinding() async throws {
        let report = ProcessInfo.processInfo.environment["MOON_RABBIT_MEASURE_FIND"] == "1"
        for depth in report ? [200, 2_000, 20_000] : [2_000] {
            let home = try makeLoginHistoryHome()
            defer { try? FileManager.default.removeItem(at: home) }
            let study = LiveFindStudy(home: home)
            defer { study.close() }
            try await study.fill(depth)
            let before = try findFootprint()
            try await study.measureService(depth, runs: report ? 10 : 0)
            await drainTerminalCallbacks()
            let after = try findFootprint()
            var usage = rusage()
            try #require(getrusage(RUSAGE_SELF, &usage) == 0)
            print("FIND_MEMORY,\(depth),\(before),\(after),\(usage.ru_maxrss)")
        }
    }

    private func findFootprint() throws -> UInt64 {
        var usage = task_vm_info_data_t()
        let size = MemoryLayout.size(ofValue: usage) / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(size)
        let status = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: integer_t.self, capacity: size) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        try #require(status == KERN_SUCCESS)
        return usage.phys_footprint
    }
}

extension LiveFindStudy {
    func measureService(_ depth: Int, runs: Int) async throws {
        board.clearContents()
        try #require(board.setString("not in this terminal", forType: .string))
        let view = session.terminal
        for index in 0...runs {
            let marker = "active-\(index);"
            let progress = Task.detached { [session, bytes] in
                try await Task.sleep(for: .milliseconds(1))
                return try await measureServiceTurn(
                    session, file: bytes, marker: marker, index: index)
            }
            let start = DispatchTime.now().uptimeNanoseconds
            view.performFindPanelAction(item)
            let returned = DispatchTime.now().uptimeNanoseconds
            let result = try await progress.value
            try #require(view.selectedPlainText == nil && !session.isScrolledBack)
            print(
                "FIND_SERVICE,\(depth),\(index),\(returned - start),\(result.start < returned),"
                    + "\(result.draw),\(result.input),\(result.received)")
            if runs > 0 { try await Task.sleep(for: .milliseconds(50)) }
        }
        let expected = Data(String(repeating: "\u{1b}[0nz", count: runs + 1).utf8)
        try #require(try Data(contentsOf: bytes) == expected)
    }
}

private struct FindServiceTurn {
    let start: UInt64
    let draw: UInt64
    let input: UInt64
    let received: UInt64
}

private func measureServiceTurn(_ session: PrismSession, file: URL, marker: String, index: Int)
    async throws -> FindServiceTurn
{
    let payload = Array(("\r\n" + marker + "\u{1b}[5n").utf8)
    let start = DispatchTime.now().uptimeNanoseconds
    session.dataReceived(slice: payload[...])
    async let observed = observeDraw(session, marker: marker)
    let input = try await MainActor.run {
        try #require(session.send([122]))
        return DispatchTime.now().uptimeNanoseconds - start
    }
    let expected = (index + 1) * 5
    while try Data(contentsOf: file).count < expected {
        guard DispatchTime.now().uptimeNanoseconds - start < 5_000_000_000 else {
            throw WaitFailure.timeout("controlled terminal to receive the reply and input")
        }
        try await Task.sleep(for: .microseconds(200))
    }
    let received = DispatchTime.now().uptimeNanoseconds - start
    let draw = try await observed - start
    return FindServiceTurn(start: start, draw: draw, input: input, received: received)
}

@MainActor
private func observeDraw(_ session: PrismSession, marker: String) async throws -> UInt64 {
    let view = session.terminal
    let deadline = ContinuousClock.now + .seconds(5)
    while !view.string.contains(marker) {
        guard ContinuousClock.now < deadline else {
            throw WaitFailure.timeout("new terminal frame")
        }
        await Task.yield()
    }
    return DispatchTime.now().uptimeNanoseconds
}
