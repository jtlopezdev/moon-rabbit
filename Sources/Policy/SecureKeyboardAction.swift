// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

enum SecureKeyboardAction {
    case enable, disable

    static func reconcile(requested: Bool, eligible: Bool, held: Bool) -> Self? {
        let shouldHold = requested && eligible
        guard shouldHold != held else { return nil }
        return shouldHold ? .enable : .disable
    }
}
