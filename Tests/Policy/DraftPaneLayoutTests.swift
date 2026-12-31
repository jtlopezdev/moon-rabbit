// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Foundation
import Testing

@testable import MoonRabbit

struct DraftPaneLayoutTests {
    @Test
    func holdOnlyAnExplicitVisibleReferenceInTheUpperHalf() {
        let bounds = CGRect(x: 0, y: 12, width: 350, height: 384)
        let reference = CGRect(x: 6, y: bounds.midY - 8, width: 100, height: 16)
        expectPolicy(
            DraftPaneLayout.keepTop,
            ((reference.offsetBy(dx: 0, dy: -1), bounds), true), ((reference, bounds), false),
            ((reference.offsetBy(dx: 0, dy: 1), bounds), false),
            ((reference.offsetBy(dx: 0, dy: -210), bounds), false), ((.zero, bounds), false))
        expectPolicy(
            DraftPaneLayout.wholeRows, ((324, 16), 320), ((320, 16), 320), ((172, 16.5), 165))
    }

    @Test
    func editingKeepsRoomForTheReceivingPrompt() {
        pane(.editing, (355, 418)).check(height: 306)
        pane(.editing, (355, 442), selection: (2, true)).check(height: 330)
    }

    @Test
    func checkingLetsTheAnswerStayVisibleInEitherSplit() {
        pane(.checking, (720, 212), selection: (3, true)).check(height: 152)
        pane(.checking, (350, 450), preview: true).check(height: 272)
        pane(.checking, (350, 164), selection: (2, true)).check(height: 104)
        pane(.checking, (123, 211), selection: (3, false)).check(height: 211, terminal: false)
        #expect(DraftPaneLayout.Mode.checking.barHeight == 0)
        #expect(DraftPaneLayout.Mode.editing.barHeight == 40)
    }

    @Test
    func fullAndCompactReviewHaveDisjointSurfaces() {
        pane(.editing, (500, 746), preview: true, find: true).check(
            height: 506, document: (500, 506))
        pane(.editing, (350, 417)).check(height: 417, terminal: false, document: (350, 417))
        pane(.editing, (124, 130), find: true).check(
            height: 130, terminal: false, document: (350, 338))
        pane(.collapsed, (320, 92)).check(height: 40, document: (350, 40))
        pane(.collapsed, (124, 52), preview: true, find: true).check(height: 30)
    }

    private func pane(
        _ mode: DraftPaneLayout.Mode, _ size: (width: CGFloat, height: CGFloat),
        preview: Bool = false, find: Bool = false, selection: (Int, Bool)? = nil
    ) -> DraftPaneLayout {
        let bounds = CGSize(width: size.width, height: size.height)
        if let selection {
            return .init(
                size: bounds, mode: mode, preview: preview, find: find, selection: selection)
        }
        return .init(size: bounds, mode: mode, preview: preview, find: find)
    }
}

extension DraftPaneLayout {
    fileprivate func check(
        height: CGFloat, terminal: Bool = true, document: (width: CGFloat, height: CGFloat)? = nil,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(self.height == height, sourceLocation: sourceLocation)
        #expect(showsTerminal == terminal, sourceLocation: sourceLocation)
        if let document {
            let size = CGSize(width: document.width, height: document.height)
            #expect(self.document == size, sourceLocation: sourceLocation)
        }
    }
}

struct SharingWindowGeometryTests {
    private let frame = CGRect(x: 180, y: 80, width: 720, height: 482)
    private func sharing(_ frame: CGRect, on screen: CGRect?) -> SharingWindowGeometry {
        SharingWindowGeometry(
            frame: frame, minimumSize: CGSize(width: 260, height: 150),
            chromeHeight: 32, available: screen)
    }

    @Test
    func preservesTheGridAndRestoresOnlyAnUntouchedFrame() {
        let geometry = sharing(frame, on: CGRect(x: 0, y: 0, width: 1440, height: 900))
        #expect(geometry.expanded == CGRect(x: 180, y: 80, width: 1108, height: 482))
        #expect(geometry.minimum == CGSize(width: 648, height: 482))
        #expect(geometry.withoutSidebar(geometry.expanded) == frame)
        let resized = geometry.expanded.insetBy(dx: -10, dy: -10)
        #expect(geometry.withoutSidebar(resized) == resized)
    }

    @Test
    func fitsOtherDisplaysAndLeavesFullScreenAlone() {
        let screen = CGRect(x: -900, y: -200, width: 900, height: 490)
        let geometry = sharing(frame, on: screen)
        #expect(geometry.expanded == CGRect(x: -900, y: -192, width: 900, height: 482))
        #expect(sharing(screen, on: nil).expanded == screen)
        let tiny = sharing(CGRect(x: -700, y: -200, width: 260, height: 150), on: screen)
        #expect(tiny.expanded.origin == CGPoint(x: -700, y: -200))
        #expect(tiny.expanded.size == tiny.minimum)
    }
}
