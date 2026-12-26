// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The same session owns both sides. Building a document uses only the
/// sampled value. Committing can refuse or abandon a retired session.
struct PrismFindSource: Sendable {
    let cells: Int
    let document: @Sendable () -> PrismFindDocument
    let commit: @MainActor (_ scroll: Int, _ retrying: Bool) -> TerminalFindAdmission?
}

struct PrismFindRequest: Sendable {
    let text: String
    let settings: TerminalFindOptions
    let forward: Bool
    let previous: PrismFindPosition?

    func search(in document: PrismFindDocument) -> PrismFindResult {
        let after = previous?.occurrence(in: document, text: text, settings: settings)
        do {
            let hit = try document.find(text, settings: settings, forward: forward, after: after)
            guard let hit else { return .missing }
            return .found(PrismFindPosition(hit, in: document, text: text, settings: settings))
        } catch {
            return .invalid
        }
    }
}

enum PrismFindResult: Sendable {
    case found(PrismFindPosition)
    case missing, invalid

    var scroll: Int {
        if case .found(let position) = self { return position.hit.scroll }
        return 0
    }
}

/// Retain only the selected viewport. The same physical range can refer to
/// a different occurrence after a wrap, repaint, resize or alternate page.
struct PrismFindPosition: Sendable {
    let hit: PrismFindDocument.Hit
    private let text: String
    private let settings: TerminalFindOptions
    private let alternate: Bool
    private let rows: [PrismFindDocument.Row]

    init(
        _ hit: PrismFindDocument.Hit, in document: PrismFindDocument,
        text: String, settings: TerminalFindOptions
    ) {
        self.hit = hit
        self.text = text
        self.settings = settings
        alternate = document.alternate
        rows = Array(document.viewport(scroll: hit.scroll))
    }

    func occurrence(in document: PrismFindDocument, text: String, settings: TerminalFindOptions)
        -> NSRange?
    {
        guard self.text.utf8.elementsEqual(text.utf8), self.settings == settings,
            alternate == document.alternate
        else { return nil }
        let unchanged = rows.elementsEqual(document.viewport()) { lhs, rhs in
            lhs.joined == rhs.joined && lhs.unused == rhs.unused && lhs.startsWide == rhs.startsWide
                && lhs.text.utf8.elementsEqual(rhs.text.utf8)
        }
        return unchanged ? hit.occurrence : nil
    }
}

extension PrismSession {
    // Only value copies cross the intake lock. Both text projection and
    // matching run outside it, as do AppKit and the view's callbacks.
    func findSource() -> PrismFindSource? {
        guard !isClosed else { return nil }
        let (page, sampled) = sampleForFind()
        return PrismFindSource(
            cells: (page.historyCount + page.rows) * page.columns,
            document: {
                PrismFindDocument(
                    rows: page.textRows(), first: page.historyCount - page.scrolledBack,
                    height: page.rows, alternate: page.alternate)
            },
            commit: { [weak self] scroll, retrying in
                self?.commitFind(sampled, scroll: scroll, retrying: retrying)
            })
    }
}
