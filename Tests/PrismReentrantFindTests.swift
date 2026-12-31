// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

@MainActor
@Suite(.serialized, FixtureScope())
struct PrismReentrantFindTests {
    @Test(arguments: [TerminalFindAdmission.apply, .retry, .busy])
    func previousOnTheSameQueryOwnsTheResult(decision: TerminalFindAdmission) {
        let search = NestedSearch().scoped()
        search.onCommit = {
            search.view.findAction(.previous)
            return decision
        }
        search.view.findAction(.next)
        #expect(search.commits == 2)
        #expect(search.view.selectedRange() == NSRange(8..<11))
        #expect(search.view.accessibilitySelectedText() == "old")
        #expect(search.view.findBar == nil)
        search.view.findAction(.next, selecting: 0..<3)
    }

    @Test(arguments: [(false, 3, 12..<15), (true, 1, 8..<11)])
    func nestedFindOwnsTheWorker(replaceSource: Bool, commits: Int, selection: Range<Int>)
        async throws
    {
        let search = NestedSearch().scoped()
        let view = search.view
        if replaceSource {
            let source = view.findSource
            view.findSource = {
                view.findSource = source
                search.background = true
                view.findAction(.previous)
                return nil
            }
        } else {
            search.onCommit = {
                search.replaceQuery("new")
                search.background = true
                view.findAction(.next)
                view.findAction(.next)
                return nil
            }
        }
        view.findAction(.next)
        if !replaceSource { #expect(view.liveFind?.pending == true) }
        try await view.waitForFind()
        #expect(search.commits == commits)
        #expect(view.selectedRange() == NSRange(selection))
        if !replaceSource { #expect(view.selectedPlainText == "new") }
    }

    @Test(arguments: [(true, 4..<7), (false, 2..<6)])
    func selectionDuringFindCommitWins(repaint: Bool, selection: Range<Int>) throws {
        let search = NestedSearch().scoped()
        let view = search.view
        let newer = NSRange(selection)
        let token =
            repaint
            ? try #require(view.textStorage).whenEdited { view.setSelectedRange(newer) } : nil
        defer { if let token { NotificationCenter.default.removeObserver(token) } }
        search.onCommit = {
            if repaint {
                let cells = view.string.map { prismCell(String($0), underline: true) }
                view.show([cells], cursor: nil, revision: 2)
            } else {
                view.setSelectedRange(newer, affinity: .upstream, stillSelecting: true)
            }
            return .apply
        }
        view.findAction(.next)
        #expect(search.commits == 1)
        #expect(view.selectedRange() == newer)
        if repaint {
            #expect(view.selectedPlainText == "new")
        } else {
            #expect(view.selectionAffinity == .upstream)
        }
    }

    @Test
    func aTemporaryLossOfPermissionCannotAuthorizeAWrongResult() {
        let search = NestedSearch().scoped()
        search.onCommit = {
            search.view.canCopy = { false }
            return .apply
        }
        search.view.findAction(.next)
        #expect(search.commits == 1)
        #expect(search.view.selectedRange().length == 0)
        search.view.canCopy = { true }
        search.view.findAction(.next, selecting: 0..<3)
    }
}

@MainActor
private final class NestedSearch: TestFixture {
    let view = PrismTerminalView(400, 180)
    private let board = NSPasteboard.withUniqueName()
    var commits = 0
    var background = false
    var onCommit: (() -> TerminalFindAdmission?)?

    init() {
        view.findPasteboard = board
        replaceQuery("old")
        let text = "old new old new"
        view.showRows(text, revision: 1)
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
