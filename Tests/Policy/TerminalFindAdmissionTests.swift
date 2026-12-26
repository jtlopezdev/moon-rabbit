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
}
