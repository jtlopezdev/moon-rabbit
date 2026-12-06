// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

enum TerminalPastePolicy {
    static func additionalApproval(for text: String) -> (bracketed: Bool, unbracketed: Bool) {
        (bracketed: false, unbracketed: text.utf8.contains(0x0d))
    }
}
