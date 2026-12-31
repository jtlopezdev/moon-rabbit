// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    private static let claim = "testDenied failed. Expected 403, received 401."

    enum LogReview: CustomTestStringConvertible {
        case ranges(reverse: Bool)
        case compact(CompactLog)
        case burst(height: CGFloat)

        var testDescription: String {
            switch self {
            case .ranges(let reverse): "ranges reverse=\(reverse)"
            case .compact(let log): "compact \(log.run.title)"
            case .burst(let height): "burst \(height)"
            }
        }

        var setup: (LongDraft, CGFloat) {
            switch self {
            case .ranges: (.suite, 760)
            case .compact(let log): (log.run, 760)
            case .burst(let height): (.upload, height)
            }
        }
    }

    @Test(arguments: [
        LogReview.ranges(reverse: false), .ranges(reverse: true),
        .compact(.status), .compact(.traceback()), .burst(height: 680), .burst(height: 760),
    ])
    func reviewedLogKeepsTheClaimBesideEveryCitation(_ review: LogReview) async throws {
        let (run, height) = review.setup
        let split = try makeSharingSplit(shell: run.shell)
        let draft = try await askAboutLog(run, in: split, height: height)
        let bytes = try await submitKeyboardReview(draft, in: split, layout: review)
        let visits = try await showReply(review, to: draft, in: split)
        for (index, suffix) in visits.enumerated() {
            try await visitCitation(suffix, index: index, review: review, draft: draft, in: split)
            try await verifyPastedBytes(bytes, at: split.bytes)
        }
        if case .ranges(let reverse) = review {
            let id = draft.excerpt.id
            try await split.checkLargeRange(reverse ? id : id + ":13-27", draft)
            try await verifyPastedBytes(bytes, at: split.bytes)
            split.source.sendText("xx\r")
            try await expectOutput("\npending-xx", in: split.source.string)
        } else {
            try split.app.type(.z, in: split.source)
            try await expectOutput("echo pending-z", in: split.source.string)
            try await verifyPastedBytes(bytes, at: split.bytes)
        }
        #expect(split.clipboardUnchanged)
        if case .compact(let log) = review {
            try await visitCitation(log.short, index: nil, review: review, draft: draft, in: split)
            try await verifyPastedBytes(bytes, at: split.bytes)
        }
    }

    private func showReply(
        _ review: LogReview, to draft: TerminalSelectionSharing, in split: SharingSplit
    ) async throws -> [String] {
        switch review {
        case .ranges(let reverse):
            let id = draft.excerpt.id
            let reply =
                "\(Self.claim)\r\n(\(id):16-18). 9 tests ran (\(id):27).\r\n(\(id):13-27) (\(id):16-17)"
            try await rerunLog(.suite, reply: reply, in: split)
            return reverse ? ["27", "16-18", "27", "16-17"] : ["16-18", "27", "16-18"]
        case .compact(let log):
            try await presentTestResult(log, in: split, draft: draft)
            return [log.short, "27", log.short, "16-18", "27", "16-18"]
        case .burst:
            try await showShortenedAnswer(draft, after: .upload, in: split)
            try split.rejectBareNumber()
            return ["17", "24"]
        }
    }

    private func visitCitation(
        _ suffix: String, index: Int?, review: LogReview, draft: TerminalSelectionSharing,
        in split: SharingSplit
    ) async throws {
        let pane = split.destination
        let token = "\(draft.excerpt.id):\(suffix)"
        let reader = try #require(draft.reader)
        let address = try #require(draft.excerpt.resolve(token))
        let text = reader.textView
        let compact: Bool
        if case .compact = review { compact = true } else { compact = false }
        let literal = compact ? "(\(token))" : token
        let rect = try visibleText(literal, in: pane)
        try split.clickCitation(at: NSPoint(x: rect.midX, y: rect.midY))
        if case .burst = review {
            try await split.checkDelay(suffix, reader: reader)
        } else {
            try #require(split.window.firstResponder === text)
            try #require(text.selectedRange() == address.range)
            if !compact { split.window.contentView?.layoutSubtreeIfNeeded() }
            try assertVisibleGlyphs(address.range, in: text)
            await drainTerminalCallbacks()
            try verifyClaim(
                review, visit: (index, suffix, text), address: address, draft: draft, in: split)
        }
        _ = try visibleText(literal, in: pane)
        try split.perform(.type(.escape, in: text), .expect(.focused(split.source)))
    }

    private func verifyClaim(
        _ review: LogReview, visit: (Int?, String, NSTextView), address: SharedCitation,
        draft: TerminalSelectionSharing,
        in split: SharingSplit
    ) throws {
        let (index, suffix, text) = visit
        if case .compact(let log) = review {
            let label = try #require(draft.reader?.status)
            if suffix == "16-18" { try expectCheckedLineContrast(label) }
            try captureReview(split.window, name: "\(log.run.title)-\(suffix)")
            try checkContext(
                log, address: address, draft: draft, text: text,
                copyTo: index == nil ? split.fixture.board : nil)
            _ = try visibleText(log.claim, in: split.destination)
        } else if case .ranges(let reverse) = review {
            let position = try #require(index)
            try captureReview(split.window, name: "suite-\(reverse)-\(position)")
            try #require(text.selectedRange() == address.range)
            try assertVisibleGlyphs(address.range, in: text)
            _ = try visibleText(Self.claim, in: split.destination)
        }
    }
}

extension SharingSplit {
    fileprivate func checkLargeRange(_ token: String, _ draft: TerminalSelectionSharing)
        async throws
    {
        let pane = destination
        let reader = try #require(draft.reader)
        let address = try #require(draft.excerpt.resolve(token))
        try #require(window.makeFirstResponder(pane))
        pane.selectOccurrence(token)
        let action = address.lines == nil ? "Show excerpt" : "Show lines 13–27"
        try app.pressSelectionButton(action, in: window)
        await drainTerminalCallbacks()
        let text = reader.textView
        try #require(text.selectedRange() == address.range)
        let scroll = try #require(text.enclosingScrollView)
        try captureReview(window, name: address.lines == nil ? "suite-whole" : "suite-long")
        let first = try text.fullGlyph(at: address.range.location)
        #expect(scroll.documentVisibleRect.contains(first))
        text.scrollToEndOfDocument(nil)
        await drainTerminalCallbacks()
        let end = try text.fullGlyph(at: NSMaxRange(address.range) - 1)
        #expect(scroll.documentVisibleRect.contains(end))
        #expect(text.selectedRange() == address.range)
        try perform(.type(.escape, in: text), .expect(.focused(pane)))
        try #require(window.makeFirstResponder(source))
    }
}
