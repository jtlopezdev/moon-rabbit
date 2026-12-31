// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// Text and host shortcuts arrive as bytes. Keep terminal keys symbolic until admission.
public enum LiveInput: Equatable, Sendable {
    case bytes([UInt8])
    /// An unmodified click on the current shell input, in zero-based cells.
    case promptClick(column: Int, row: Int)
    case key(LiveKey, modifiers: LiveKey.Modifiers = [])
}

/// Terminal keys after the host has handled shortcuts, composition and word motion.
/// The raw value is the unmodified suffix, without its CSI or SS3 introducer.
public enum LiveKey: String, Sendable {
    case up = "A"
    case down = "B"
    case right = "C"
    case left = "D"
    case home = "H"
    case end = "F"
    case f1 = "P"
    case f2 = "Q"
    case f3 = "R"
    case f4 = "S"
    case insert = "2~"
    case delete = "3~"
    case pageUp = "5~"
    case pageDown = "6~"
    case f5 = "15~"
    case f6 = "17~"
    case f7 = "18~"
    case f8 = "19~"
    case f9 = "20~"
    case f10 = "21~"
    case f11 = "23~"
    case f12 = "24~"

    public struct Modifiers: OptionSet, Sendable {
        public let rawValue: UInt8

        public init(rawValue: UInt8) { self.rawValue = rawValue }

        public static let shift = Self(rawValue: 1)
        public static let alt = Self(rawValue: 2)
        public static let control = Self(rawValue: 4)
    }
}

extension LiveSession {
    /// Resolve against this continuation, including mode changes since the last draw.
    /// Inspecting the bytes leaves scrollback and pending parser input untouched.
    public func encode(_ request: LiveInput) -> [UInt8] {
        switch request {
        case .bytes(let bytes): bytes
        case .promptClick(let column, let row): promptClick(column: column, row: row)
        case .key(let key, let modifiers): encode(key, modifiers)
        }
    }

    private func encode(_ key: LiveKey, _ modifiers: LiveKey.Modifiers) -> [UInt8] {
        let flags = modifiers.intersection([.shift, .alt, .control])
        let suffix = key.rawValue
        if suffix.hasSuffix("~") {
            let extra = flags.isEmpty ? "" : ";\(1 + flags.rawValue)"
            return Array("\u{1b}[\(suffix.dropLast())\(extra)~".utf8)
        }
        if !flags.isEmpty {
            return Array("\u{1b}[1;\(1 + flags.rawValue)\(suffix)".utf8)
        }
        let ss3 = applicationCursor || [LiveKey.f1, .f2, .f3, .f4].contains(key)
        return [27, ss3 ? 79 : 91] + suffix.utf8
    }
}
