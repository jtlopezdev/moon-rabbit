// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func measureOnePassageWithoutCopyingTheViewport() async throws {
        let measure = ProcessInfo.processInfo.environment["MOON_RABBIT_MEASURE_PASSAGE"] == "1"
        let sizes = measure ? [(720, 482), (1440, 920), (2500, 1440)] : [(720, 482)]
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = try await fixture.ready()
        let view = session.terminal
        let window = try #require(view.window)
        for (width, height) in sizes {
            window.setContentSize(NSSize(width: width, height: height))
            window.contentView?.layoutSubtreeIfNeeded()
            for separator in [false, true] {
                try await loadExcerptFixture(session, separator: separator)
                try timeSelection(in: session, whole: false, separator: separator, measure: measure)
                try timeSelection(in: session, whole: true, separator: separator, measure: measure)
            }
            if measure { try timeOrdinaryPresentation(columns: view.columns, rows: view.rows) }
        }
        try #require(session.process.sendCount == 0)
    }

    private func loadExcerptFixture(_ session: PrismSession, separator: Bool) async throws {
        let view = session.terminal
        let unit = "\u{1b}[33mNotice\u{1b}[0m received "
        let label = String(repeating: unit, count: max(1, (view.columns - 4) / 16))
        var rows = Array(repeating: label, count: view.rows)
        rows[0] = separator ? "outside\u{2028}" : "outside"
        rows[rows.count / 2] = "Café 🐇"
        rows[rows.count / 2 + 1] = "retry later"
        try await session.presentUpdate("\u{1b}[2J\u{1b}[H" + rows.joined(separator: "\r\n"))
        let range = (view.string as NSString).range(of: "Café 🐇\nretry later")
        try #require(range.location != NSNotFound)
        view.setSelectedRange(range)
        try #require(view.copyActivity != nil)
    }

    private func timeSelection(
        in session: PrismSession, whole: Bool, separator: Bool, measure: Bool
    ) throws {
        let view = session.terminal
        let expected =
            whole
            ? session.machine.textRows().suffix(view.rows).map(\.text).joined(separator: "\n")
            : "Café 🐇\nretry later"
        if whole { view.setSelectedRange(NSRange(location: 0, length: view.string.utf16.count)) }
        var durations = [UInt64]()
        for _ in 0..<(measure ? 28 : 1) {
            let start = DispatchTime.now().uptimeNanoseconds
            let result = autoreleasepool {
                session.captureReading(.selection, byteLimit: 1_048_576)
            }
            durations.append(DispatchTime.now().uptimeNanoseconds - start)
            try #require(result == .retained(expected))
        }
        guard measure else { return }
        let label = whole ? "FULL_COST" : "PASSAGE_COST"
        let times = durations.dropFirst(3).sorted()
        print("\(label),\(view.columns),\(view.rows),\(separator),\(times[12]),\(times[23])")
    }

    private func timeOrdinaryPresentation(columns: Int, rows: Int) throws {
        let view = PrismTerminalView(frame: NSRect(x: 0, y: 0, width: 680, height: 414))
        try #require(view.copyActivity == nil)
        let row = (0..<columns).map { PrismViewCell(text: "i", bold: $0 % 16 < 7) }
        var frame = Array(repeating: row, count: rows)
        let joins = Array(repeating: false, count: rows)
        var durations = [UInt64]()
        for n in 0..<28 {
            frame[rows - 1][0] = PrismViewCell(text: n % 2 == 0 ? "1" : "2")
            let start = DispatchTime.now().uptimeNanoseconds
            autoreleasepool { view.show(frame, cursor: nil, joins: joins) }
            durations.append(DispatchTime.now().uptimeNanoseconds - start)
        }
        let times = durations.dropFirst(3).sorted()
        print("PAINT_COST,\(columns),\(rows),false,\(times[12]),\(times[23])")
    }
}
