// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MoonRabbit

struct TerminalFindAdmissionTests {
    @Test(arguments: [false, true])
    func onlyTheSameObservationCanBeApplied(retrying: Bool) {
        let decide = TerminalFindAdmission.decide
        #expect(decide(9, 9, retrying) == .apply)
        #expect(decide(9, 10, retrying) == (retrying ? .busy : .retry))
        #expect(decide(.max, 0, retrying) == (retrying ? .busy : .retry))
    }

    @Test
    func keepOnlySmallLiteralsInTheInitiatingEvent() {
        let background = TerminalFindAdmission.useWorker
        #expect(!background(1_000_000, 0, true))
        #expect(!background(65_536, 512, false))
        #expect(background(65_537, 1, false))
        #expect(background(80, 513, false))
        #expect(background(80, 1, true))
        #expect(TerminalFindAdmission.canQueue(waiting: 63))
        #expect(!TerminalFindAdmission.canQueue(waiting: 64))
    }
}
