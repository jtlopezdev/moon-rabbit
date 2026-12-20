// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm

@testable import MoonRabbit

@MainActor
final class LegacyFindControls: TerminalFindControls, TerminalFindBar {
    weak var findBarDelegate: TerminalFindBarDelegate?

    // SwiftTerm places the bar eight points below the pane edge. Preserve
    // its original 44-point layout inside the shortest 52-point pane.
    override var feedbackInsets: (above: CGFloat, below: CGFloat) { (2, 2) }

    // Startup assigns activity after constructing the session. Read it when the bar opens.
    static func provider(for terminal: SystemAppearanceTerminalView) -> () -> any TerminalFindBar {
        { [weak terminal] in LegacyFindControls(log: terminal?.copyActivity?.runtime) }
    }

    var options: SearchOptions {
        SearchOptions(
            caseSensitive: settings.caseSensitive, regex: settings.regex,
            wholeWord: settings.wholeWord)
    }

    func setFindStatus(_ status: TerminalFindStatus) {
        switch status {
        case .notFound: showFeedback(.notFound)
        case .message(let text): showFeedback(.message(text))
        case .none, .found, .matches: showFeedback(.clear)
        @unknown default: showFeedback(.clear)
        }
    }

    override func dispatch(_ command: TerminalFindCommand) {
        switch command {
        case .dismiss: findBarDelegate?.findBarClose(self)
        case .edit: findBarDelegate?.findBarSearchTextChanged(self)
        case .options: findBarDelegate?.findBarOptionsChanged(self)
        case .navigate(let forward): findBarDelegate?.findBar(self, findNext: forward)
        }
    }
}
