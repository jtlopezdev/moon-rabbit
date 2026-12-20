// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import SwiftTerm

@testable import MoonRabbit

extension SwiftTermSession {
    var hasScrollableHistory: Bool { terminal.canScroll }
    var supportsSemanticHistory: Bool { true }
    var isScrolledBack: Bool { terminal.scrollPosition < 1 && hasScrollableHistory }

    func clearScrollback() { terminal.clearScrollback() }
    func scrollbackExportData() -> Data { terminal.scrollbackExportData() }

    func performHistoryAction(_ action: TerminalHistoryAction) {
        switch action {
        case .previousPrompt, .nextPrompt:
            terminal.scrollToSemanticPrompt(searchingUpward: action == .previousPrompt)
        case .returnToLive:
            // Clamp to the live edge and resume following under one lock, even as output arrives.
            terminal.scrollTo(row: .max)
        case .lastFailedCommand:
            terminal.scrollToLastSemanticCommand(matching: TerminalHistory.isFailure)
        case .selectLastCommandOutput:
            terminal.selectSemanticCommandOutput()
        }
    }
}
