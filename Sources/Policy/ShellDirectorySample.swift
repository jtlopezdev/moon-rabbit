// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

struct ShellDirectorySample: Equatable {
    let launch: String?
    let current: String?
    let hasChild: Bool

    // A failed lookup after a cd must never send a new shell back to the
    // original project. The pane keeps its last observation for restoration.
    func destination(observedLiveDirectory: Bool) -> String? {
        current ?? (observedLiveDirectory ? nil : launch)
    }
}
