// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MoonRabbit

struct ShellDirectorySampleTests {
    @Test(arguments: [false, true])
    func useTheLaunchPathOnlyUntilTheFirstLiveObservation(observed: Bool) {
        let pending = ShellDirectorySample(launch: "/project", current: nil, hasChild: true)
        let live = ShellDirectorySample(launch: "/project", current: "/next", hasChild: true)
        let ended = ShellDirectorySample(launch: "/home", current: nil, hasChild: false)
        #expect(
            pending.destination(observedLiveDirectory: observed) == (observed ? nil : "/project"))
        #expect(live.destination(observedLiveDirectory: observed) == "/next")
        #expect(ended.destination(observedLiveDirectory: observed) == (observed ? nil : "/home"))
    }
}
