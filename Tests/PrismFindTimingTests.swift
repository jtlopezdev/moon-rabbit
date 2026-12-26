// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func measureFindOnAChangingTerminal() async throws {
        let report = ProcessInfo.processInfo.environment["MOON_RABBIT_MEASURE_FIND"] == "1"
        for depth in report ? [200, 2_000, 20_000] : [200] {
            let home = try makeLoginHistoryHome()
            defer { try? FileManager.default.removeItem(at: home) }
            let study = LiveFindStudy(home: home)
            defer { study.close() }
            try await study.fill(depth)
            for delay in report ? [0, -1, 8, 2] : [-1] {
                for index in 0...(report ? 10 : 0) {
                    let result = try await study.measure(depth, delay: delay, index: index)
                    #expect(result == "right" || (delay > 0 && result == "refused"))
                }
            }
        }
    }
}

/// Use the ordinary Find action, a private pasteboard and real PTY replies.
/// Only the optional measurement uses wall-clock overlap. Race tests use barriers.
@MainActor
private final class LiveFindStudy {
    let session = PrismSession(frame: NSRect(x: 0, y: 0, width: 720, height: 450))
    let board = NSPasteboard.withUniqueName()
    let item = NSMenuItem()
    private var firstTurn: UInt64 = 0
    private let bytes: URL
    private var expected = Data()

    init(home: URL) {
        bytes = home.appending(path: "received")
    }

    func close() {
        session.close()
        board.releaseGlobally()
    }

    func fill(_ depth: Int) async throws {
        let view = session.terminal
        view.findPasteboard = board
        board.setString("FAIL", forType: .string)
        item.tag = Int(NSFindPanelAction.next.rawValue)
        let script =
            #"/bin/stty raw -echo && exec 3>received && printf 'ready' && exec /bin/cat >&3"#
        session.launch(shellFixture(script).startingIn(bytes.deletingLastPathComponent().path))
        try await waitFor("raw recipient") { view.string.hasPrefix("ready") }
        let row = "log " + String(repeating: "01234567", count: 7)
        var body = Array(repeating: row, count: depth + view.rows)
        body[depth / 2] = "FAIL one"
        body[depth / 2 + 1] = "PASS two"
        let text = "\u{1b}[H\u{1b}[2J" + body.joined(separator: "\r\n")
        session.dataReceived(slice: Array(text.utf8)[...])
        await drainTerminalCallbacks()
        try #require(session.machine.historyCount == depth)
    }

    func measure(_ depth: Int, delay: Int, index: Int) async throws -> String {
        reset()
        let view = session.terminal
        let feed = feedWhileSearching(delay)
        let start = DispatchTime.now().uptimeNanoseconds
        DispatchQueue.main.async { self.firstTurn = DispatchTime.now().uptimeNanoseconds - start }
        view.performFindPanelAction(item)
        while view.selectedRange().length == 0 && !refused
            && DispatchTime.now().uptimeNanoseconds - start < 2_000_000_000
        {
            await Task.yield()
        }
        let elapsed = DispatchTime.now().uptimeNanoseconds - start
        let result = outcome
        feed.cancel()
        let count = await feed.value
        await drainTerminalCallbacks()
        try await checkReplies(count)
        let settled = outcome
        #expect(result == settled)
        print(
            "FIND_PROBE,\(depth),\(delay),\(index),\(result),\(settled),\(firstTurn),\(elapsed),\(count)"
        )
        return result
    }

    private func reset() {
        session.scroll(by: -session.machine.scrolledBack)
        let view = session.terminal
        view.setSelectedRange(NSRange(location: 0, length: 0))
        let bar = view.subviews.compactMap { $0 as? TerminalFindControls }.first
        bar?.showFeedback(.clear)
    }

    private var outcome: String {
        let view = session.terminal
        guard let selected = view.selectedPlainText else { return refused ? "refused" : "none" }
        return selected == "FAIL" && view.string.hasPrefix("FAIL one") ? "right" : "wrong"
    }

    private var refused: Bool {
        let bar = session.terminal.subviews.compactMap { $0 as? TerminalFindControls }.first
        guard let bar, !bar.isHidden else { return false }
        let stacks = bar.subviews.compactMap { $0 as? NSStackView }
        return stacks.flatMap(\.views).contains {
            !$0.isHidden && ($0 as? NSTextField)?.stringValue == "Output changed. Find again."
        }
    }

    private func checkReplies(_ count: Int) async throws {
        expected.append(contentsOf: String(repeating: "\u{1b}[0n", count: count).utf8)
        try await waitFor("protocol replies") {
            try Data(contentsOf: self.bytes).count >= self.expected.count
        }
        try #require(try Data(contentsOf: bytes) == expected)
    }

    private func feedWhileSearching(_ delay: Int) -> Task<Int, Never> {
        let bytes = Array("\r\ntick\u{1b}[5n".utf8)
        if delay < 0 { session.dataReceived(slice: bytes[...]) }
        return Task.detached { [session] in
            if delay <= 0 { return delay < 0 ? 1 : 0 }
            var count = 0
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(delay)) } catch { break }
                session.dataReceived(slice: bytes[...])
                count += 1
            }
            return count
        }
    }
}
