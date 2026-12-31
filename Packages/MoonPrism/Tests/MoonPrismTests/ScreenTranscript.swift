// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

func blank(_ columns: Int, _ rows: Int) throws -> Screen {
    try Screen(rows: Array(repeating: Array(repeating: 32, count: columns), count: rows))
}

/// Both streams delay wrapping. A history budget (including zero) enables recording.
func transcript(
    _ columns: Int, _ rows: Int, history: Int? = nil, after text: String? = nil
) throws -> (Screen, StreamState) {
    let screen = try blank(columns, rows)
    let start =
        try history.map { try screen.stream(scrollbackLimit: $0) }
        ?? screen.stream(wrap: .delayed)
    guard let text else { return (screen, start) }
    return (screen, try screen.feed(text, from: start).state)
}

extension StreamEvent {
    static func cursor(_ row: Int, _ column: Int) -> Self {
        .reply(Array("\u{1b}[\(row);\(column)R".utf8))
    }
}

extension Screen {
    func feed(_ text: String, from state: StreamState) throws -> StreamStep {
        try feed(Array(text.utf8), from: state)
    }
}

/// A prefix uses its zero-based row and length. Exports specify their byte limit.
enum StreamEvidence {
    case start(Int, Int, LineStart)
    case end(Int, Int, LineEnding)
    case text(Int, String)
    case bytes(Int, [UInt8])
}

extension StreamState {
    /// Inspect the same continuation before taking the next branch.
    @discardableResult
    func checked(
        _ facts: StreamEvidence..., sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> Self {
        for fact in facts {
            switch fact {
            case .start(let row, let prefix, let expected):
                let value = try lineStart(row: row, prefixLength: prefix)
                #expect(value == expected, "\(fact)", sourceLocation: sourceLocation)
            case .end(let row, let prefix, let expected):
                let value = try lineEnding(row: row, prefixLength: prefix)
                #expect(value == expected, "\(fact)", sourceLocation: sourceLocation)
            case .text(let limit, let expected):
                let value = String(decoding: try scrollbackExport(byteLimit: limit), as: UTF8.self)
                #expect(value == expected, "\(fact)", sourceLocation: sourceLocation)
            case .bytes(let limit, let expected):
                let value = try scrollbackExport(byteLimit: limit)
                #expect(value == expected, "\(fact)", sourceLocation: sourceLocation)
            }
        }
        return self
    }
}
