// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

struct TerminalFontChoice: Equatable {
    static let system = TerminalFontChoice(family: nil)

    let family: String?
    var title: String { family ?? "System Monospace" }
}
