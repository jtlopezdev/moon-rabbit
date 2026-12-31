// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox

extension PrismTerminalView {
    override func keyDown(with event: NSEvent) {
        guard window == nil || window?.firstResponder === self else { return }
        guard !event.modifierFlags.contains(.command) else { return super.keyDown(with: event) }
        let key = PrismViewKey(event: event, meta: optionAsMetaKey)
        if composition.hasMarkedText() || key.isText, composition.consume(event) { return }
        if event.modifierFlags.contains(.shift), let delta = pageDelta(Int(event.keyCode)) {
            onScroll?(delta)
            return
        }
        if let input = key.input { onInput?(input) }
    }

    private func pageDelta(_ code: Int) -> Int? {
        switch code {
        case kVK_PageUp: rows
        case kVK_PageDown: -rows
        default: nil
        }
    }
}
