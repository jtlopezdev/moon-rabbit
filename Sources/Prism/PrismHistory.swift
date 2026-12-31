// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension PrismSession {
    func performHistoryAction(_ action: TerminalHistoryAction) {
        guard !isClosed else { return }
        if action == .returnToLive { return scroll(by: .min) }
        let (sample, revision) = sampleForFind()
        let top = sample.historyCount - sample.scrolledBack
        if action == .selectLastCommandOutput {
            guard let range = sample.commands.last(where: { $0.completed })?.outputRows else {
                return
            }
            return selectOutput(range, in: sample, revision: revision)
        }
        let target = sample.destination(action, from: top)
        guard let target else { return }
        terminal.liveFind?.cancel()
        _ = commitFind(revision, scroll: top - target, retrying: false)
    }

    private func selectOutput(_ range: Range<Int>, in sample: PrismMachine, revision: UInt64) {
        guard let row = range.last, let end = sample.document.end(of: row) else { return }
        terminal.liveFind?.cancel()
        let top = sample.historyCount - sample.scrolledBack
        let destination = min(sample.historyCount, range.lowerBound)
        guard commitFind(revision, scroll: top - destination, retrying: false) == .apply,
            terminal.displayedRevision == liveRevision
        else { return }
        terminal.selectHistory(from: PrismPosition(row: range.lowerBound, offset: 0), to: end)
    }
}

extension PrismMachine {
    fileprivate func destination(_ action: TerminalHistoryAction, from top: Int) -> Int? {
        switch action {
        case .previousPrompt: commands.lazy.map(\.row).filter { $0 < top }.max()
        case .nextPrompt: commands.lazy.map(\.row).filter { $0 > top }.min()
        case .lastFailedCommand:
            commands.last { $0.status.map(TerminalHistory.isFailure) == true }?.row
        case .selectLastCommandOutput, .returnToLive: nil
        }
    }
}
