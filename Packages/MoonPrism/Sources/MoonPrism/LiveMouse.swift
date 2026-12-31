// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// A pointer event at a zero-based cell, after the host has reserved local gestures.
public struct LiveMouseSample: Equatable, Sendable {
    public enum Button: UInt8, Hashable, Sendable {
        case left, middle, right

        fileprivate var mask: UInt8 { 1 << rawValue }
    }

    public enum Action: Equatable, Sendable {
        case press(Button)
        case release(Button)
        case drag(Button)
        case move
    }

    public let action: Action
    public let column: Int
    public let row: Int
    public let modifiers: LiveKey.Modifiers

    public init(
        _ action: Action, column: Int, row: Int, modifiers: LiveKey.Modifiers = []
    ) {
        self.action = action
        self.column = column
        self.row = row
        self.modifiers = modifiers
    }
}

public enum LiveMouseAction: Equatable, Sendable {
    /// Tracking is unavailable. The host can select text or follow a link.
    case local
    /// Tracking owns the event, but it requires no bytes.
    case ignored
    case report([UInt8])
}

extension LiveSession {
    private var tracksMouse: Bool {
        phase == .running && scrolledBack == 0 && mouse.tracking != nil
    }

    /// Inspect a proposal without acquiring a button or consuming motion.
    public func mouseAction(_ sample: LiveMouseSample) -> LiveMouseAction {
        guard tracksMouse else { return .local }
        return mouse.action(sample, size: size)
    }

    /// Commit the host's decision on the same continuation used for inspection.
    /// A declined press cannot start a drag. A physical release ends the gesture
    /// even when the host cannot write the release packet.
    @discardableResult
    public mutating func applyMouse(
        _ sample: LiveMouseSample, admitted: Bool
    ) -> LiveMouseAction {
        let action = mouseAction(sample)
        if case .report = action, !mouse.pressOnly {
            mouse.record(sample, size: size, admitted: admitted)
        }
        return action
    }

    /// The host lost ownership, for example when a view was detached.
    public mutating func cancelMouse() {
        mouse.cancel()
    }

    /// Propose up to 500 wheel presses at the same cell. Nil means local scrolling.
    public func wheelReport(
        lines: Int, column: Int, row: Int, modifiers: LiveKey.Modifiers = []
    ) -> [UInt8]? {
        guard tracksMouse, !mouse.pressOnly, lines != 0 else { return nil }
        let cell = MouseCell(column: column, row: row, size: size, sgr: mouse.sgr)
        let press = cell.packet(lines > 0 ? 64 : 65, modifiers: modifiers, sgr: mouse.sgr)
        let count = Int(min(lines.magnitude, 500))
        if count == 1 { return press }
        var bytes = [UInt8]()
        bytes.reserveCapacity(count * press.count)
        for _ in 0..<count { bytes.append(contentsOf: press) }
        return bytes
    }
}

struct LiveMouse: Sendable {
    var tracking: Int? {
        didSet { if oldValue != tracking { cancel() } }
    }
    var sgr = false {
        didSet { if oldValue != sgr { cancel() } }
    }
    var pressOnly: Bool { tracking == 9 }
    private var buttons: UInt8 = 0
    private var last: MouseCell?

    mutating func cancel() {
        buttons = 0
        last = nil
    }

    fileprivate func action(_ sample: LiveMouseSample, size: LiveSize) -> LiveMouseAction {
        let cell = MouseCell(column: sample.column, row: sample.row, size: size, sgr: sgr)
        if pressOnly {
            guard case .press(let button) = sample.action else { return .ignored }
            return .report(cell.packet(button.rawValue, modifiers: [], sgr: sgr))
        }
        guard let code = code(for: sample.action, moved: cell != last) else { return .ignored }
        let bytes = cell.packet(
            code, modifiers: sample.modifiers, sgr: sgr, release: sample.isRelease)
        return .report(bytes)
    }

    private func code(for action: LiveMouseSample.Action, moved: Bool) -> UInt8? {
        switch action {
        case .press(let button): return button.rawValue
        case .release(let button):
            guard buttons & button.mask != 0 else { return nil }
            return sgr ? button.rawValue : 3
        default: return moved ? motion(action) : nil
        }
    }

    private func motion(_ action: LiveMouseSample.Action) -> UInt8? {
        switch action {
        case .drag(let button):
            guard tracking != 1000, buttons & button.mask != 0 else { return nil }
            return 32 + button.rawValue
        case .move where tracking == 1003 && buttons == 0: return 35
        default: return nil
        }
    }

    fileprivate mutating func record(_ sample: LiveMouseSample, size: LiveSize, admitted: Bool) {
        switch sample.action {
        case .press(let button):
            if admitted { buttons |= button.mask } else { buttons &= ~button.mask }
        case .release(let button): buttons &= ~button.mask
        default: break
        }
        if admitted {
            last = MouseCell(column: sample.column, row: sample.row, size: size, sgr: sgr)
        }
    }
}

extension LiveMouseSample {
    fileprivate var isRelease: Bool {
        if case .release = action { return true }
        return false
    }
}

private struct MouseCell: Equatable, Sendable {
    let x: Int
    let y: Int

    init(column: Int, row: Int, size: LiveSize, sgr: Bool) {
        // Legacy coordinates have one byte each, offset by 32. Clamp before
        // adding one, including for observations at either extreme of Int.
        let width = sgr ? size.columns : min(223, size.columns)
        let height = sgr ? size.rows : min(223, size.rows)
        x = min(max(0, column), width - 1) + 1
        y = min(max(0, row), height - 1) + 1
    }

    func packet(
        _ button: UInt8, modifiers: LiveKey.Modifiers, sgr: Bool, release: Bool = false
    ) -> [UInt8] {
        let code = button | ((modifiers.rawValue & 7) << 2)
        if sgr {
            let suffix = release ? "m" : "M"
            return Array("\u{1b}[<\(code);\(x);\(y)\(suffix)".utf8)
        }
        return [27, 91, 77, code + 32, UInt8(x + 32), UInt8(y + 32)]
    }
}
