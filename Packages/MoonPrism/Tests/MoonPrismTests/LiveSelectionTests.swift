// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveSelectionTests {
    @Test
    func physicalEndpointsSurviveEveryTransportCut() throws {
        let bytes = Array("1234界e\u{301} \r\n\r\n\u{1b}[8m界\u{1b}[0m!\r\nend".utf8)
        for cut in 0...bytes.count {
            var session = try terminal(5, 2, history: 8)
            _ = session.receive(bytes.prefix(cut))
            _ = session.receive(bytes.dropFirst(cut))
            let document = session.document
            #expect(document.rows == 0..<5)
            #expect(document.viewport == 3..<5)
            let start = LivePosition(row: 0, offset: 2)
            let end = try #require(document.end(of: 3))
            let selection = try #require(document.selection(from: end, to: start))
            #expect(selection == document.selection(from: start, to: end))
            let selected = try #require(document.text(for: selection))
            #expect(selected.utf8.elementsEqual("34界e\u{301} \n\n  !".utf8))
            #expect(document.content(in: selection.rows)?.joins == [false, true, false, false])
        }
    }
}

extension LiveSelectionTests {
    @Test
    func malformedPointsCannotSplitSurrogatesOrEscapeThePage() throws {
        let document = try terminal(4, 2, showing: "a😀b\r\nc").document
        let first = LivePosition(row: 0, offset: 1)
        for invalid in [
            first, .init(row: 0, offset: 2), .init(row: 0, offset: .max),
            .init(row: -1, offset: 0), .init(row: 1, offset: .min), .init(row: .max, offset: 0),
        ] {
            #expect(document.selection(from: first, to: invalid) == nil)
        }
        #expect(document.content(in: -1..<0) == nil)
        #expect(document.text(in: 1..<3) == nil)
        #expect(document.text(in: 0..<2)?.text == "a😀b\nc")
        #expect(document.end(of: 2) == nil)
        let end = LivePosition(row: 0, offset: 3)
        let selected = try #require(document.selection(from: first, to: end))
        #expect(document.text(for: selected) == "😀")
        let shorter = try terminal(4, 2).document
        #expect(shorter.text(for: selected) == nil)
    }

    @Test
    func selectionFollowsSurvivingRowsUntilTheFirstEviction() throws {
        var session = try terminal(6, 2, history: 2, showing: "a\r\nb\r\nc\r\nd")
        let old = session.document
        let start = LivePosition(row: 1, offset: 0)
        let end = LivePosition(row: 2, offset: 1)
        let selection = try #require(old.selection(from: start, to: end))
        session.scroll(by: .max)
        #expect(session.document.viewport == 0..<2)
        #expect(session.document.rebased(selection, from: old) == selection)
        session.read("\r\ne")
        let moved = try #require(session.document.rebased(selection, from: old))
        #expect(moved.rows == 0..<2)
        #expect(session.document.text(for: moved) == "b\nc")
        session.read("\r\nb")
        #expect(session.document.rebased(selection, from: old) == nil)
        #expect(old.text(for: selection) == "b\nc")
    }

    @Test
    func replacingWithTheSameBytesDoesNotTransferSelection() throws {
        let session = try terminal(6, 2, history: 2, showing: "a\r\nb\r\nc")
        let old = session.document
        let start = LivePosition(row: 0, offset: 0)
        let end = LivePosition(row: 2, offset: 1)
        let selection = try #require(old.selection(from: start, to: end))
        for edit in ["\rc", "\u{1b}[3J", "\u{1b}[?1049h", String(repeating: "\r\nx", count: 5)] {
            var next = session
            next.read(edit)
            #expect(next.document.rebased(selection, from: old) == nil)
        }
        var resized = session
        _ = resized.resize(try liveSize(7, 2))
        #expect(resized.document.rebased(selection, from: old) == nil)
    }
}

extension LiveSelectionTests {
    @Test
    func aFullRingCanMoveWithoutChangingViewportCoordinates() throws {
        var session = try terminal(4, 2, history: 1, showing: "same\r\nsame\r\nsame")
        let old = session.document
        let first = LivePosition(row: 1, offset: 0)
        let selected = try #require(old.selection(from: first, to: .init(row: 1, offset: 4)))
        session.read("\r\nsame")
        let next = session.document
        #expect(next.viewport == old.viewport)
        #expect(next.viewportMoved(from: old))
        let moved = try #require(next.rebased(selected, from: old))
        #expect(moved.rows == 0..<1)
        #expect(next.text(for: moved) == "same")
        session.scroll(by: .max)
        #expect(session.document.viewportMoved(from: next))
        #expect(!next.viewportMoved(from: next))
    }
}
