// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

enum AttentionNotificationChange: Equatable {
    case unchanged
    case clear
    case observe(episode: UInt64, deliver: Bool)

    static func reconcile(
        from previous: UInt64?, to current: UInt64?, inBackground: Bool
    ) -> Self {
        guard previous != current else { return .unchanged }
        guard let current else { return .clear }
        // Observing a foreground episode prevents it from replaying in the background.
        return .observe(episode: current, deliver: inBackground)
    }
}
