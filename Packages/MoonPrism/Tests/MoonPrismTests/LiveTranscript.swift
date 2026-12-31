// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

func liveSize(_ columns: Int, _ rows: Int, sourceLocation: SourceLocation = #_sourceLocation) throws
    -> LiveSize
{
    try #require(LiveSize(columns: columns, rows: rows), sourceLocation: sourceLocation)
}

func terminal(
    _ columns: Int, _ rows: Int, history: Int? = nil, showing text: String? = nil,
    sourceLocation: SourceLocation = #_sourceLocation
) throws -> LiveSession {
    try terminal(
        liveSize(columns, rows, sourceLocation: sourceLocation), history: history, showing: text,
        sourceLocation: sourceLocation)
}

func terminal(
    _ size: LiveSize, history: Int? = nil, showing text: String? = nil,
    sourceLocation: SourceLocation = #_sourceLocation
) throws -> LiveSession {
    var session =
        history.map { LiveSession(size: size, historyLimit: $0) } ?? LiveSession(size: size)
    try #require(session.start() == true, sourceLocation: sourceLocation)
    if let text { session.expectOutput(text, sourceLocation: sourceLocation) }
    return session
}

extension LiveSession {
    var visible: [String] { viewport().map { $0.map(\.text).joined() } }

    @discardableResult
    mutating func read(_ text: String) -> [LiveEffect] {
        receive(Array(text.utf8)[...])
    }

    /// One delivery, with its ordered effects and optional exported text.
    mutating func expectOutput(
        _ text: String, effects: [LiveEffect] = [], exports: String? = nil,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let actual = read(text)
        #expect(actual == effects, "After \(text.debugDescription)", sourceLocation: sourceLocation)
        if let exports {
            #expect(
                export() == exports, "After \(text.debugDescription)",
                sourceLocation: sourceLocation)
        }
    }
}

extension LiveObservation {
    static func output(_ text: String) -> Self { .output(Array(text.utf8)) }
}

extension LiveEffect {
    static func reply(_ text: String) -> Self { .reply(Array(text.utf8)) }
}

extension LiveReplay {
    func check(
        effects expected: [[LiveEffect]], scrolledBack: Int,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(effects == expected, sourceLocation: sourceLocation)
        #expect(state.scrolledBack == scrolledBack, sourceLocation: sourceLocation)
    }
}
