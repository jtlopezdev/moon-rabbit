// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

// AppKit routes an entire gesture to the owner of the press. Keep consuming
// its drag and up even if the child stops tracking before the release.
typealias PrismMouse = Set<PrismMouseButton>

extension PrismTerminalView {
    func installMouseTracking() {
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.activeInKeyWindow, .inVisibleRect, .mouseMoved],
                owner: self, userInfo: nil))
    }

    func cancelMouse() { fileSession?.cancelMouse() }

    func beginMouse(_ button: PrismMouseButton, with event: NSEvent) -> Bool {
        mouse.remove(button)
        let flags = event.modifierFlags
        guard !flags.contains(.command) else { return false }
        if button == .left, !flags.isDisjoint(with: [.shift, .option]) { return false }
        return reportMouse(.press(button), event)
    }

    func dragMouse(_ button: PrismMouseButton, with event: NSEvent) -> Bool {
        guard mouse.contains(button) else { return false }
        _ = reportMouse(.drag(button), event)
        return true
    }

    func endMouse(_ button: PrismMouseButton, with event: NSEvent) -> Bool {
        guard mouse.remove(button) != nil else { return false }
        _ = reportMouse(.release(button), event)
        return true
    }

    private func reportMouse(_ action: PrismMouseSample.Action, _ event: NSEvent) -> Bool {
        guard let window, window.firstResponder === self, window.attachedSheet == nil,
            (window.tabGroup?.selectedWindow ?? window) === window,
            let session = fileSession, session.isActivePane?() != false, session.isRunning
        else { return false }
        let point = convert(event.locationInWindow, from: nil)
        let cell = gridCellSize
        guard let column = Int(exactly: (point.x / cell.width).rounded(.down)),
            let row = Int(exactly: (point.y / cell.height).rounded(.down))
        else { return false }
        let sample = PrismMouseSample(
            action, column: column, row: row, modifiers: event.modifierFlags.terminalModifiers)
        let result = session.admitMouse(sample)
        guard result != .local else { return false }
        if case .press(let button) = action { mouse.insert(button) }
        session.finishMouse(result, action: action)
        return true
    }

    override func mouseMoved(with event: NSEvent) {
        guard selectionDrag == .idle, linkPress == nil,
            event.modifierFlags.isDisjoint(with: [.shift, .option, .command]),
            reportMouse(.move, event)
        else { return super.mouseMoved(with: event) }
    }
}

extension PrismTerminalView {
    override func rightMouseDown(with event: NSEvent) {
        if !beginMouse(.right, with: event) { super.rightMouseDown(with: event) }
    }

    override func rightMouseDragged(with event: NSEvent) {
        if !dragMouse(.right, with: event) { super.rightMouseDragged(with: event) }
    }

    override func rightMouseUp(with event: NSEvent) {
        if !endMouse(.right, with: event) { super.rightMouseUp(with: event) }
    }

    override func otherMouseDown(with event: NSEvent) {
        guard event.buttonNumber == 2, beginMouse(.middle, with: event) else {
            return super.otherMouseDown(with: event)
        }
    }

    override func otherMouseDragged(with event: NSEvent) {
        guard event.buttonNumber == 2, dragMouse(.middle, with: event) else {
            return super.otherMouseDragged(with: event)
        }
    }

    override func otherMouseUp(with event: NSEvent) {
        guard event.buttonNumber == 2, endMouse(.middle, with: event) else {
            return super.otherMouseUp(with: event)
        }
    }
}

extension PrismSession {
    // Hover is an automatic reply. Only a fresh button press acknowledges
    // work, even if a new result appears while the button is held.
    fileprivate func finishMouse(
        _ result: PrismMouseAdmission, action: PrismMouseSample.Action
    ) {
        if result == .refused { return sound() }
        guard result == .admitted else { return }
        if action == .move { return writer.drain() }
        if case .press = action { return finishInput(nil, acknowledge: true) }
        finishInput(nil, acknowledge: false)
    }
}
