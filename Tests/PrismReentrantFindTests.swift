// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

@MainActor
@Suite(.serialized)
struct PrismReentrantFindTests {
    @Test(arguments: [TerminalFindAdmission.apply, .retry, .busy])
    func previousOnTheSameQueryOwnsTheResult(decision: TerminalFindAdmission) {
        let search = NestedSearch()
        defer { search.close() }
        search.onCommit = {
            search.navigate(.previous)
            return decision
        }
        search.navigate(.next)
        #expect(search.commits == 2)
        #expect(search.view.selectedRange() == NSRange(location: 8, length: 3))
        #expect(search.view.accessibilitySelectedText() == "old")
        #expect(search.view.subviews.compactMap { $0 as? TerminalFindControls }.isEmpty)
        search.navigate(.next)
        #expect(search.view.selectedRange() == NSRange(location: 0, length: 3))
    }

    @Test
    func decliningTheOldCommitCannotCancelANewWorker() async throws {
        let search = NestedSearch()
        defer { search.close() }
        search.onCommit = {
            search.replaceQuery("new")
            search.background = true
            search.navigate(.next)
            search.navigate(.next)
            return nil
        }
        search.navigate(.next)
        #expect(search.view.liveFind?.pending == true)
        try await search.view.waitForFind()
        #expect(search.commits == 3)
        #expect(search.view.selectedRange() == NSRange(location: 12, length: 3))
        #expect(search.view.selectedPlainText == "new")
    }

    @Test
    func aNestedSearchCanReplaceItsOwnSource() async throws {
        let search = NestedSearch()
        defer { search.close() }
        let source = search.view.findSource
        search.view.findSource = {
            search.view.findSource = source
            search.background = true
            search.navigate(.previous)
            return nil
        }
        search.navigate(.next)
        try await search.view.waitForFind()
        #expect(search.commits == 1)
        #expect(search.view.selectedRange() == NSRange(location: 8, length: 3))
    }

    @Test
    func aSelectionDuringARepaintAlsoRetiresTheCommit() throws {
        let search = NestedSearch()
        defer { search.close() }
        let view = search.view
        let storage = try #require(view.textStorage)
        let newer = NSRange(location: 4, length: 3)
        let center = NotificationCenter.default
        let token = center.addObserver(
            forName: NSTextStorage.didProcessEditingNotification, object: storage, queue: nil
        ) { _ in
            MainActor.assumeIsolated { search.view.setSelectedRange(newer) }
        }
        defer { center.removeObserver(token) }
        search.onCommit = {
            let cells = view.string.map { PrismViewCell(text: String($0), underline: true) }
            view.show([cells], cursor: nil, revision: 2)
            return .apply
        }
        search.navigate(.next)
        #expect(search.commits == 1)
        #expect(view.selectedRange() == newer)
        #expect(view.selectedPlainText == "new")
    }

    @Test
    func anIndependentSelectionDuringCommitWins() {
        let search = NestedSearch()
        defer { search.close() }
        let newer = NSRange(location: 2, length: 4)
        search.onCommit = {
            search.view.setSelectedRange(newer, affinity: .upstream, stillSelecting: true)
            return .apply
        }
        search.navigate(.next)
        #expect(search.commits == 1)
        #expect(search.view.selectedRange() == newer)
        #expect(search.view.selectionAffinity == .upstream)
    }

    @Test
    func aTemporaryLossOfPermissionCannotAuthorizeAWrongResult() {
        let search = NestedSearch()
        defer { search.close() }
        search.onCommit = {
            search.view.canCopy = { false }
            return .apply
        }
        search.navigate(.next)
        #expect(search.commits == 1)
        #expect(search.view.selectedRange().length == 0)
        search.view.canCopy = { true }
        search.navigate(.next)
        #expect(search.view.selectedRange() == NSRange(location: 0, length: 3))
    }
}

@MainActor
private final class NestedSearch {
    let view = PrismTerminalView(frame: NSRect(x: 0, y: 0, width: 400, height: 180))
    private let board = NSPasteboard.withUniqueName()
    var commits = 0
    var background = false
    var onCommit: (() -> TerminalFindAdmission?)?

    init() {
        view.findPasteboard = board
        replaceQuery("old")
        let text = "old new old new"
        view.show([text.map { PrismViewCell(text: String($0)) }], cursor: nil, revision: 1)
        view.findSource = { [weak self] in
            guard let self else { return nil }
            return PrismFindSource(
                cells: self.background ? 100_000 : 80, page: nil,
                document: {
                    PrismFindDocument(rows: [(text, 0, false, false)], first: 0, height: 1)
                },
                commit: { [weak self] _, _ in self?.commit() })
        }
    }

    private func commit() -> TerminalFindAdmission? {
        commits += 1
        guard let callback = onCommit else { return .apply }
        onCommit = nil
        return callback()
    }

    func navigate(_ direction: NSFindPanelAction) {
        let item = NSMenuItem()
        item.tag = Int(direction.rawValue)
        view.performFindPanelAction(item)
    }

    func replaceQuery(_ text: String) {
        board.clearContents()
        board.setString(text, forType: .string)
    }

    func close() {
        onCommit = nil
        view.liveFind?.cancel()
        board.releaseGlobally()
    }
}
