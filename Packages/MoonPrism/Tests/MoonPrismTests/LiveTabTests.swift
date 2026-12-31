// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveTabTests {
    private let csi = "\u{1b}["

    private func reply(_ column: Int, row: Int = 1) -> LiveEffect {
        .reply("\(csi)\(row);\(column)R")
    }

    @Test(arguments: [("Z", 9), ("0Z", 9), ("2Z", 1), ("999Z", 1), ("65535Z", 1)])
    func backwardTabsTakeEffectAtTheFinalByte(command: String, column: Int) throws {
        var parent = try terminal(20, 3)
        parent.expectOutput("\t\t\(csi)6n", effects: [reply(17)])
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
            branch.expectOutput("X")
            #expect(branch.export() == String(repeating: " ", count: column - 1) + "X\n\n\n")
        }
        parent.expectOutput("\(csi)6n", effects: [reply(17)], exports: "\n\n\n")
    }

    @Test
    func tabsUseStopsStrictlyOnEitherSideOfTheCursor() throws {
        var child = try terminal(20, 3)
        for (start, previous, next) in [(1, 1, 9), (9, 1, 17), (10, 9, 17), (20, 17, 20)] {
            let place = "\(csi)\(start)G"
            child.expectOutput(place + csi + "Z")
            child.expectOutput(csi + "6n", effects: [reply(previous)])
            child.expectOutput(place + "\t")
            child.expectOutput(csi + "6n", effects: [reply(next)])
        }
        child.expectOutput("\(csi)19G\(csi)2Z\(csi)6n", effects: [reply(9)])
    }

    @Test
    func countedTabPreservesTheWideGlyphUnderTheCursorAndTheSavedPosition() throws {
        var child = try terminal(41, 3, showing: "\(csi)16G\(csi)s界\(csi)41G")
        let before = child.viewport()
        // The third stop is column 17, the second cell of 界.
        child.expectOutput("\(csi)3Z")
        #expect(child.viewport() == before)
        child.expectOutput(csi + "6n", effects: [reply(17)])
        child.expectOutput("X")
        #expect(child.export() == String(repeating: " ", count: 16) + "X\n\n\n")
        child.expectOutput("\(csi)u\(csi)6n", effects: [reply(16)])
    }

    @Test
    func backwardTabUsesTheAddressedColumnOnTheActivePage() throws {
        var child = try terminal(20, 3, showing: "\t\t\(csi)?1049h")
        child.expectOutput("\(csi)1;10f\(csi)2d\(csi)6n", effects: [reply(10, row: 2)])
        child.expectOutput("\(csi)Z\(csi)6n", effects: [reply(9, row: 2)])
        child.expectOutput("\(csi)?1049l\(csi)6n", effects: [reply(17)])
    }

    @Test
    func aBackwardTabCancelsPendingWrapOnTheSameRow() throws {
        var parent = try terminal(9, 3, showing: "\(csi)3;1H123456789")
        var moved = parent
        moved.expectOutput(csi + "Z")
        moved.expectOutput(csi + "6n", effects: [reply(1, row: 3)])
        moved.expectOutput("\u{301}X", exports: "\n\nX23456789\n")
        #expect(moved.historyCount == 0)
        parent.expectOutput("X")
        #expect(parent.historyCount == 1)
    }

    @Test
    func unfinishedTabUsesTheGeometryWhenZArrives() throws {
        let parent = try terminal(20, 3, showing: "\t\t" + csi)
        let resize = LiveObservation.resize(try liveSize(2, 3))
        let finish = LiveObservation.output("Z")
        let query = LiveObservation.output(csi + "6n")
        let early = parent.replay([finish, resize, query])
        let late = parent.replay([resize, finish, query])
        #expect(early.effects == [[], [], [reply(2)]])
        #expect(late.effects == [[], [], [reply(1)]])
        #expect(early.state.viewport() == late.state.viewport())
        #expect(parent.cursor?.column == 16)
    }

    @Test
    func unsupportedOrCancelledSequencesDoNotTab() throws {
        var child = try terminal(20, 3, showing: "\t\t")
        for body in ["?Z", ">Z", "1:2Z", " Z", "65536Z"] {
            child.expectOutput(csi + body + csi + "6n", effects: [reply(17)])
        }
        child.expectOutput("\(csi)2\u{18}Z\(csi)6n", effects: [reply(18)])
        #expect(child.export() == String(repeating: " ", count: 16) + "Z\n\n\n")
    }
}
