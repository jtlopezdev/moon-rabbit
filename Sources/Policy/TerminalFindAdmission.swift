// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

/// Search can finish after intake has changed the source. Only the observation
/// that justified a result may be scrolled or presented. Retry at most once.
enum TerminalFindAdmission {
    case apply, retry, busy

    static func decide(sampled: UInt64, live: UInt64, retrying: Bool) -> Self {
        if sampled == live { return .apply }
        return retrying ? .busy : .retry
    }

    /// The small literal case should finish in the initiating event. Keep
    /// full-history projections and arbitrary patterns off the main actor.
    static func useWorker(cells: Int, length: Int, regex: Bool) -> Bool {
        length > 0 && (regex || cells > 65_536 || length > 512)
    }

    static func canQueue(waiting: Int) -> Bool { waiting < 64 }
}
