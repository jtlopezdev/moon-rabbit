// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing

@testable import MoonRabbit

struct DraftPaneLayoutTests {
    @Test
    func useTwoPartialEdgesForOneCompleteParagraph() {
        let visible = CGRect(x: 0, y: 20, width: 300, height: 100)
        let first = CGRect(x: 0, y: 0, width: 300, height: 40)
        let last = first.offsetBy(dx: 0, dy: 100)
        func top(_ a: CGRect, _ b: CGRect) -> CGFloat? {
            DraftPaneLayout.readingTop(visible: visible, first: a, last: b)
        }
        #expect(top(first, last) == 40)
        #expect(top(first, last.offsetBy(dx: 0, dy: -4)) == 38)
        #expect(top(first, last.insetBy(dx: 0, dy: -2)) == -1)
        #expect(top(first, CGRect(x: 0, y: 100, width: 300, height: 41)) == 0)
        #expect(top(first, last.offsetBy(dx: 0, dy: 1)) == nil)
        #expect(top(first.offsetBy(dx: 0, dy: 20), last) == nil)
        #expect(top(first, last.offsetBy(dx: 0, dy: -20)) == nil)
    }

    @Test
    func holdOnlyAnExplicitVisibleReferenceInTheUpperHalf() {
        let bounds = CGRect(x: 0, y: 12, width: 350, height: 384)
        let reference = CGRect(x: 6, y: bounds.midY - 8, width: 100, height: 16)
        #expect(DraftPaneLayout.keepTop(reference: reference.offsetBy(dx: 0, dy: -1), in: bounds))
        #expect(!DraftPaneLayout.keepTop(reference: reference, in: bounds))
        #expect(!DraftPaneLayout.keepTop(reference: reference.offsetBy(dx: 0, dy: 1), in: bounds))
        #expect(
            !DraftPaneLayout.keepTop(reference: reference.offsetBy(dx: 0, dy: -210), in: bounds))
        #expect(!DraftPaneLayout.keepTop(reference: .zero, in: bounds))
        #expect(DraftPaneLayout.wholeRows(in: 324, cell: 16) == 320)
        #expect(DraftPaneLayout.wholeRows(in: 320, cell: 16) == 320)
        #expect(DraftPaneLayout.wholeRows(in: 172, cell: 16.5) == 165)
    }

    @Test
    func editingKeepsRoomForTheReceivingPrompt() {
        let size = CGSize(width: 355, height: 418)
        let editor = DraftPaneLayout(size: size, mode: .editing, preview: false, find: false)
        #expect(editor.height == 306 && editor.showsTerminal)
        let multiple = DraftPaneLayout(
            size: CGSize(width: 355, height: 442), mode: .editing, preview: false, find: false,
            selection: (2, true))
        #expect(multiple.height == 330 && multiple.showsTerminal)
    }

    @Test
    func checkingLetsTheAnswerStayVisibleInEitherSplit() {
        let lower = DraftPaneLayout(
            size: CGSize(width: 720, height: 212), mode: .checking, preview: false, find: false,
            selection: (3, true))
        #expect(lower.showsTerminal && lower.height == 152)
        let right = DraftPaneLayout(
            size: CGSize(width: 350, height: 450), mode: .checking, preview: true, find: false)
        #expect(right.showsTerminal && right.height == 272)
        let short = DraftPaneLayout(
            size: CGSize(width: 350, height: 164), mode: .checking, preview: false, find: false,
            selection: (2, true))
        #expect(short.showsTerminal && short.height == 104)
        let tiny = DraftPaneLayout(
            size: CGSize(width: 123, height: 211), mode: .checking, preview: false, find: false,
            selection: (3, false))
        #expect(!tiny.showsTerminal && tiny.height == 211)
        #expect(DraftPaneLayout.Mode.checking.barHeight == 0)
        #expect(DraftPaneLayout.Mode.editing.barHeight == 40)
    }

    @Test
    func fullAndCompactReviewHaveDisjointSurfaces() {
        let ample = DraftPaneLayout(
            size: CGSize(width: 500, height: 746), mode: .editing, preview: true, find: true)
        #expect(ample.showsTerminal && ample.height == 506)
        #expect(ample.document == CGSize(width: 500, height: 506))
        let short = DraftPaneLayout(
            size: CGSize(width: 350, height: 417), mode: .editing, preview: false, find: false)
        #expect(!short.showsTerminal && short.height == 417)
        #expect(short.document == CGSize(width: 350, height: 417))
        let tiny = DraftPaneLayout(
            size: CGSize(width: 124, height: 130), mode: .editing, preview: false, find: true)
        #expect(!tiny.showsTerminal && tiny.height == 130)
        #expect(tiny.document == CGSize(width: 350, height: 338))
        let bar = DraftPaneLayout(
            size: CGSize(width: 320, height: 92), mode: .collapsed, preview: false, find: false)
        #expect(bar.showsTerminal && bar.height == 40)
        #expect(bar.document == CGSize(width: 350, height: 40))
        let minimum = DraftPaneLayout(
            size: CGSize(width: 124, height: 52), mode: .collapsed, preview: true, find: true)
        #expect(minimum.showsTerminal && minimum.height == 30)
    }
}
