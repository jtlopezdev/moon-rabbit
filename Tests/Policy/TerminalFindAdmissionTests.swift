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
        expectPolicy(
            TerminalFindAdmission.useWorker(cells:length:regex:),
            ((1_000_000, 0, true), false), ((65_536, 512, false), false),
            ((65_537, 1, false), true), ((80, 513, false), true), ((80, 1, true), true))
        expectPolicy(TerminalFindAdmission.canQueue, (63, true), (64, false))
    }
}
