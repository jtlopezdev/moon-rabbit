// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func sharingExpandedPreviewTracksEditsInADockedDraft() async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = try await fixture.ready()
        let host = try #require(session.view.window as? TerminalWindow)
        let report = ProcessInfo.processInfo.environment["MOON_RABBIT_MEASURE_PREVIEW"] == "1"
        for count in [3, 1_000, 10_000] {
            let sample = try DockedPreview(count: count, host: host, fixture: fixture)
            defer { sample.reader.close() }
            let pairs = report ? 18 : 2
            var rebuild = [Double]()
            var prefix = [Double]()
            for index in 0..<pairs {
                let times = try sample.editPair(index)
                guard index >= 3 else { continue }
                rebuild.append(times.rebuild)
                prefix.append(times.prefix)
            }
            if report {
                print(
                    "Preview µs, lines \(count), rebuild \(rebuild.sorted()[7]), prefix \(prefix.sorted()[7])"
                )
            }
        }
    }
}

@MainActor
private struct DockedPreview {
    let reader: TerminalReadingWindow
    let draft: TerminalSelectionSharing
    let text: NSTextView
    let content: NSView

    init(count: Int, host: TerminalWindow, fixture: SelectionFixture) throws {
        let line = "cache miss, retry later"
        let input = Array(repeating: line, count: count).joined(separator: "\n")
        reader = TerminalReadingWindow(
            text: input, log: fixture.activity.runtime, pasteboard: fixture.board,
            title: "Shared Selection")
        draft = TerminalSelectionSharing(
            excerpt: .init(id: "MR7A31BFC0", text: input), showSource: { false },
            copy: { _ in false })
        reader.installSharing(draft)
        fixture.app.delegate.readers.present(reader, beside: host)
        content = try #require(host.contentView)
        let button = try #require(alertButton("Agent interface", in: content))
        button.performClick(nil)
        text = try #require(draft.disclosure.scroll.documentView as? NSTextView)
        try #require(text.window === host && !text.isHiddenOrHasHiddenAncestor)
        content.layoutSubtreeIfNeeded()
    }

    func editPair(_ index: Int) throws -> (rebuild: Double, prefix: Double) {
        // Matching prefix lengths keep the real incremental updater's offsets
        // valid even after changing the entire text in the comparison path.
        let questions = ["Why \(100 + index)a?", "Why \(100 + index)b?"]
        if index.isMultiple(of: 2) {
            let incremental = try edit(questions[0], rebuild: false)
            return (try edit(questions[1], rebuild: true), incremental)
        }
        let full = try edit(questions[0], rebuild: true)
        return (full, try edit(questions[1], rebuild: false))
    }

    private func edit(_ question: String, rebuild: Bool) throws -> Double {
        draft.question.stringValue = question
        let duration = ContinuousClock().measure {
            if rebuild {
                text.string = draft.prompt
            } else {
                draft.disclosure.update(question: question)
            }
            content.layoutSubtreeIfNeeded()
            text.layoutSubtreeIfNeeded()
        }
        try #require(text.string.utf8.elementsEqual(draft.prompt.utf8))
        return Double(duration.components.attoseconds) / 1e12 + Double(duration.components.seconds)
            * 1e6
    }
}
