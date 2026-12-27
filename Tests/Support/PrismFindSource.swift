// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension PrismTerminalView {
    func waitForFind() async throws {
        try await waitFor("Find to finish applying or declining its selection") {
            self.liveFind?.pending != true
        }
    }

    func useFindDocument(_ document: @escaping () -> PrismFindDocument) {
        findSource = {
            let sampled = document()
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

    func perform(
        in view: PrismTerminalView, before: @escaping @MainActor (Bool) -> Void,
        action: () throws -> Void
    ) async throws {
        let sample = view.findSource
        defer { view.findSource = sample }
        view.findSource = {
            guard let source = sample() else { return nil }
            return PrismFindSource(
                cells: source.cells, page: source.page, document: source.document
            ) {
                [self] scroll, retrying in
                before(retrying)
                guard let decision = source.commit(scroll, retrying) else { return nil }
                movements.append(scroll)
                decisions.append(decision)
                return decision
            }
        }
        try action()
        try await view.waitForFind()
    }
}
