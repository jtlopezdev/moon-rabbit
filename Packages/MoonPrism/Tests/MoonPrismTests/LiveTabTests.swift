// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

struct LiveTabTests {
    private let csi = "\u{1b}["

    private func shell(columns: Int = 20) throws -> LiveSession {
        let size = try #require(LiveSize(columns: columns, rows: 3))
        var session = LiveSession(size: size)
        try #require(session.start() == true)
        return session
    }

    private func reply(_ column: Int, row: Int = 1) -> LiveEffect {
        .reply(Array("\(csi)\(row);\(column)R".utf8))
    }

    @Test(arguments: [("Z", 9), ("0Z", 9), ("2Z", 1), ("999Z", 1), ("65535Z", 1)])
    func backwardTabsTakeEffectAtTheFinalByte(command: String, column: Int) throws {
        var parent = try shell()
        #expect(parent.read("\t\t\(csi)6n") == [reply(17)])
        let move = csi + command
        let bytes = Array((move + csi + "6n").utf8)
        for cut in 0...bytes.count {
            var branch = parent
            let first = branch.receive(bytes[..<cut])
            #expect(first == (cut == bytes.count ? [reply(column)] : []))
            #expect(branch.cursor?.column == (cut < move.utf8.count ? 16 : column - 1))
            let last = branch.receive(bytes[cut...])
            #expect(last == (cut == bytes.count ? [] : [reply(column)]))
            #expect(branch.export() == "\n\n\n")
            #expect(branch.read("X").isEmpty)
            #expect(branch.export() == String(repeating: " ", count: column - 1) + "X\n\n\n")
        }
        #expect(parent.read("\(csi)6n") == [reply(17)])
        #expect(parent.export() == "\n\n\n")
    }

    @Test
    func tabsUseStopsStrictlyOnEitherSideOfTheCursor() throws {
        var child = try shell()
        for (start, previous, next) in [(1, 1, 9), (9, 1, 17), (10, 9, 17), (20, 17, 20)] {
            let place = "\(csi)\(start)G"
            #expect(child.read(place + csi + "Z").isEmpty)
            #expect(child.read(csi + "6n") == [reply(previous)])
            #expect(child.read(place + "\t").isEmpty)
            #expect(child.read(csi + "6n") == [reply(next)])
        }
        #expect(child.read("\(csi)19G\(csi)2Z\(csi)6n") == [reply(9)])
    }

    @Test
    func countedTabPreservesTheWideGlyphUnderTheCursorAndTheSavedPosition() throws {
        var child = try shell(columns: 41)
        #expect(child.read("\(csi)16G\(csi)s界\(csi)41G").isEmpty)
        let before = child.viewport()
        // The third stop is column 17, the second cell of 界.
        #expect(child.read("\(csi)3Z").isEmpty)
        #expect(child.viewport() == before)
        #expect(child.read(csi + "6n") == [reply(17)])
        #expect(child.read("X").isEmpty)
        #expect(child.export() == String(repeating: " ", count: 16) + "X\n\n\n")
        #expect(child.read("\(csi)u\(csi)6n") == [reply(16)])
    }

    @Test
    func backwardTabUsesTheAddressedColumnOnTheActivePage() throws {
        var child = try shell()
        #expect(child.read("\t\t\(csi)?1049h").isEmpty)
        #expect(child.read("\(csi)1;10f\(csi)2d\(csi)6n") == [reply(10, row: 2)])
        #expect(child.read("\(csi)Z\(csi)6n") == [reply(9, row: 2)])
        #expect(child.read("\(csi)?1049l\(csi)6n") == [reply(17)])
    }

    @Test
    func aBackwardTabCancelsPendingWrapOnTheSameRow() throws {
        var parent = try shell(columns: 9)
        #expect(parent.read("\(csi)3;1H123456789").isEmpty)
        var moved = parent
        #expect(moved.read(csi + "Z").isEmpty)
        #expect(moved.read(csi + "6n") == [reply(1, row: 3)])
        #expect(moved.read("\u{301}X").isEmpty)
        #expect(moved.export() == "\n\nX23456789\n")
        #expect(moved.historyCount == 0)
        #expect(parent.read("X").isEmpty)
        #expect(parent.historyCount == 1)
    }

    @Test
    func unfinishedTabUsesTheGeometryWhenZArrives() throws {
        var parent = try shell()
        #expect(parent.read("\t\t" + csi).isEmpty)
        let resize = LiveObservation.resize(try #require(LiveSize(columns: 2, rows: 3)))
        let finish = LiveObservation.output(Array("Z".utf8))
        let query = LiveObservation.output(Array((csi + "6n").utf8))
        let early = parent.replay([finish, resize, query])
        let late = parent.replay([resize, finish, query])
        #expect(early.effects == [[], [], [reply(2)]])
        #expect(late.effects == [[], [], [reply(1)]])
        #expect(early.state.viewport() == late.state.viewport())
        #expect(parent.cursor?.column == 16)
    }

    @Test
    func unsupportedOrCancelledSequencesDoNotTab() throws {
        var child = try shell()
        #expect(child.read("\t\t").isEmpty)
        for body in ["?Z", ">Z", "1:2Z", " Z", "65536Z"] {
            #expect(child.read(csi + body + csi + "6n") == [reply(17)])
        }
        #expect(child.read("\(csi)2\u{18}Z\(csi)6n") == [reply(18)])
        #expect(child.export() == String(repeating: " ", count: 16) + "Z\n\n\n")
    }
}
