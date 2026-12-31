// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func prismEvidenceRevealsTheOriginalDisjointRanges() async throws {
        let (probe, session) = try ShellProbe.prism()
        let view = session.terminal
        session.runShell(#"printf 'a🐇--a🐇\033[8msecret\033[m'"#)
        try await probe.waitForEnd()
        #expect(session.selectionEvidence() == nil)
        let original = prismRanges(5..<8, 9..<14)
        view.selectedRanges = original
        let captured = session.captureReading(.selection, byteLimit: 32)
        let evidence = try #require(session.selectionEvidence())
        #expect(captured == .retained("a🐇\n     "))
        view.select(0..<3)
        #expect(evidence.isCurrent)
        #expect(evidence.reveal())
        #expect(view.selectedRanges == original)
        #expect(session.captureReading(.selection, byteLimit: 32) == captured)
    }

    @Test
    func prismEvidenceExpiresBeforeAndAfterAnIdenticalRepaint() async throws {
        let session = PrismSession.child()
        let view = session.terminal
        session.runShell(
            #"""
            /bin/stty -echo || exit 1
            printf 'same'
            IFS= read -r line && [ "$line" = go ] || exit 2
            printf '\rsame'
            IFS= read -r finish
            """#)
        try await waitFor("first observation") { view.string.hasPrefix("same") }
        view.select(0..<4)
        let evidence = try #require(session.selectionEvidence())
        let other = NSRange(2..<3)
        view.setSelectedRange(other)
        try #require(session.sendText("go\r"))
        try whileHoldingMainActor("the redraw to reach Moon Prism") { !evidence.isCurrent }
        #expect(session.selectionEvidence() == nil)
        #expect(!evidence.reveal() && view.selectedRange() == other)
        try await waitFor("a fresh presentation") { session.selectionEvidence() != nil }
        #expect(view.string.hasPrefix("same") && session.isRunning)
        #expect(!evidence.reveal() && view.selectedRange() == other)
    }

    @Test
    func prismEvidenceStaysExpiredAfterScrollAndResizeRoundTrips() async throws {
        let (probe, session) = try ShellProbe.prism()
        let view = session.terminal
        let size = view.frame.size
        let rows = String(repeating: "row\n", count: view.rows + 10)
        session.launch(shellFixture("printf '\(rows)'"))
        try await probe.waitForEnd()
        view.select(0..<3)
        let first = try #require(session.selectionEvidence())
        session.scroll(by: 1)
        session.scroll(by: -1)
        view.select(0..<3)
        let second = try #require(session.selectionEvidence())
        #expect(!first.reveal() && second.isCurrent)
        view.setFrameSize(NSSize(width: size.width + 100, height: size.height))
        view.setFrameSize(size)
        #expect(!second.reveal())
    }

    @Test
    func prismEvidenceDoesNotRetainAClosedSource() async throws {
        weak var original: PrismSession?
        let evidence: TerminalSelectionEvidence
        do {
            let (probe, session) = try ShellProbe.prism(scoped: false)
            original = session
            defer { session.close() }
            session.runShell("printf source")
            try await probe.waitForEnd()
            session.terminal.selectAll(nil)
            evidence = try #require(session.selectionEvidence())
            session.close()
            #expect(session.selectionEvidence() == nil)
            #expect(!evidence.reveal())
        }
        try await waitFor("source release") { original == nil }
        #expect(!evidence.isCurrent)
    }

    @Test
    func prismEvidenceChecksThePresentationAgainAfterSelectionCallbacks() {
        var current = true
        let evidence = TerminalSelectionEvidence(
            current: { current },
            restore: {
                current = false
                return true
            })
        #expect(!evidence.reveal())
    }
}

@MainActor
@Suite(.serialized)
struct PrismSelectionOwnershipTests {
    private func wrappedPage() -> PrismTerminalView {
        let view = PrismTerminalView(400, 180)
        view.show(page(underline: false), cursor: nil, joins: [false, true], revision: 1)
        return view
    }

    private func page(underline: Bool) -> [[PrismCell]] {
        ["A🦊", "B A🦊B"].map { row in
            row.map { prismCell(String($0), underline: underline) }
        }
    }

    @Test
    func aRepaintKeepsTheSelectionMadeDuringEditing() throws {
        let view = wrappedPage()
        let storage = try #require(view.textStorage)
        try #require(view.string == "A🦊\nB A🦊B")
        view.select(0..<5)
        let edit = SelectionEdit(view)
        let token = storage.whenEdited { edit.moveSelection() }
        defer { NotificationCenter.default.removeObserver(token) }
        view.show(page(underline: true), cursor: nil, joins: [false, true], revision: 2)
        #expect(edit.masks == [.editedAttributes])
        #expect(view.selectedRange() == edit.newer)
        #expect(view.selectionAffinity == .upstream)
        #expect(view.accessibilitySelectedTextRange() == NSRange(5..<9))
        let style = storage.attribute(.underlineStyle, at: 6, effectiveRange: nil) as? Int
        #expect(style == NSUnderlineStyle.single.rawValue)
    }

    @Test(arguments: [NSSelectionAffinity.upstream, .downstream])
    func updatingAndRemovingStyleKeepsTheWrappedCaret(affinity: NSSelectionAffinity) throws {
        let view = wrappedPage()
        // The two physical sides of this seam have the same logical offset.
        let caret = NSRange(location: affinity == .upstream ? 3 : 4, length: 0)
        view.setSelectedRanges([NSValue(range: caret)], affinity: affinity, stillSelecting: true)
        try #require(view.selectionAffinity == affinity)
        for underline in [true, false] {
            view.show(page(underline: underline), cursor: nil, joins: [false, true], revision: 2)
            #expect(view.selectedRange() == caret)
            #expect(view.selectionAffinity == affinity)
            #expect(view.accessibilitySelectedTextRange() == NSRange(3..<3))
            let style = view.textStorage?.attribute(.underlineStyle, at: 4, effectiveRange: nil)
            #expect(style as? Int == (underline ? NSUnderlineStyle.single.rawValue : 0))
        }
    }

    @Test
    func aChangedWrapOrDifferentSourceStillRetiresTheSelection() {
        let view = wrappedPage()
        view.select(0..<5)
        view.show(page(underline: true), cursor: nil, joins: [false, false], revision: 2)
        #expect(view.selectedRange().length == 0)
        view.showRows("\u{2028}", revision: 3)
        view.select(0..<1)
        let original = view.string
        view.showRows("\u{2029}", revision: 4)
        #expect(view.string == original)
        #expect(view.selectedRange().length == 0)
        #expect(view.accessibilityValue() == "\u{2029}")
    }
}

@MainActor
private final class SelectionEdit {
    let view: PrismTerminalView
    let newer = NSRange(6..<10)
    var masks = [NSTextStorageEditActions]()

    init(_ view: PrismTerminalView) { self.view = view }

    func moveSelection() {
        guard let storage = view.textStorage else { return }
        masks.append(storage.editedMask)
        view.setSelectedRange(newer, affinity: .upstream, stillSelecting: true)
    }
}

extension NSTextStorage {
    func whenEdited(_ action: @escaping @MainActor @Sendable () -> Void) -> NSObjectProtocol {
        NotificationCenter.default.addObserver(
            forName: NSTextStorage.didProcessEditingNotification, object: self, queue: nil
        ) { _ in MainActor.assumeIsolated { action() } }
    }
}
