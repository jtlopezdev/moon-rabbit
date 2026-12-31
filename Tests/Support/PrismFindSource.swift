// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension PrismTerminalView {
    var findBar: TerminalFindControls? {
        subviews.compactMap { $0 as? TerminalFindControls }.first
    }

    func waitForFind() async throws {
        try await eventually(self.liveFind?.pending != true)
    }

    func searchRows(
        _ rows: PrismFindDocument.Row..., history: @autoclosure @escaping () -> [String] = []
    ) {
        findSource = {
            let previous = history().map { ($0, 0, false, false) }
            let sampled = PrismFindDocument(
                rows: previous + rows, first: previous.count, height: rows.count)
            return PrismFindSource(
                cells: 80, page: nil,
                document: { sampled },
                commit: { lines, _ in
                    #expect(lines == 0)
                    return .apply
                })
        }
    }
}

/// Exercise the production search and admission. Change intake after matching,
/// without relying on a scheduling race or replacing the real scroll.
@MainActor
final class FindInterruption {
    private(set) var decisions = [TerminalFindAdmission]()
    private(set) var movements = [Int]()

    init(
        _ query: String, in split: SharingSplit, output: String,
        forward: Bool = true, repeatOnRetry: Bool = false
    ) async throws {
        let session = split.human
        let view = session.terminal
        let sample = view.findSource
        defer { view.findSource = sample }
        view.findSource = {
            guard let source = sample() else { return nil }
            return PrismFindSource(
                cells: source.cells, page: source.page, document: source.document
            ) {
                [self] scroll, retrying in
                if !retrying || repeatOnRetry {
                    session.dataReceived(slice: Array(output.utf8)[...])
                }
                guard let decision = source.commit(scroll, retrying) else { return nil }
                movements.append(scroll)
                decisions.append(decision)
                return decision
            }
        }
        split.findEvidence(query, forward: forward)
        try await view.waitForFind()
    }
}

extension PrismFindDocument {
    func requireHit(
        _ query: String, settings: TerminalFindOptions, forward: Bool = true, after: NSRange? = nil,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> Hit {
        try #require(
            try find(query, settings: settings, forward: forward, after: after),
            sourceLocation: sourceLocation)
    }
}
