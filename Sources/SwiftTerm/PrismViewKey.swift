// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox

/// Resolve cursor mode when the session admits the key. AppKit handles
/// modifiers and composition before the session lock is taken.
enum PrismInput: Sendable {
    case bytes([UInt8])
    case cursor(UInt8)

    func encoded(application: Bool = false) -> [UInt8] {
        switch self {
        case .bytes(let bytes): bytes
        case .cursor(let final): [27, application ? 79 : 91, final]
        }
    }
}

struct PrismViewKey {
    let event: NSEvent
    let meta: Bool

    private var code: Int { Int(event.keyCode) }
    private var flags: NSEvent.ModifierFlags { event.modifierFlags }
    private var usesMeta: Bool {
        guard flags.contains(.option) else { return false }
        let right = NSEvent.ModifierFlags(rawValue: UInt(NX_DEVICERALTKEYMASK))
        return code == kVK_Delete || (meta && !flags.contains(right))
    }

    var isText: Bool {
        !usesMeta && !flags.contains(.control) && sequence == nil
            && ![kVK_Return, kVK_ANSI_KeypadEnter, kVK_Escape, kVK_Delete, kVK_Tab].contains(
                code)
    }

    // Either Option key edits words, independently of the Meta text preference.
    private var wordMotion: String? {
        guard modifiers == 3 else { return nil }
        switch code {
        case kVK_LeftArrow: return "\u{1b}b"
        case kVK_RightArrow: return "\u{1b}f"
        default: return nil
        }
    }

    private static let cursor = [
        kVK_UpArrow: "A", kVK_DownArrow: "B", kVK_RightArrow: "C", kVK_LeftArrow: "D",
        kVK_Home: "H", kVK_End: "F",
    ]
    private static let function = [kVK_F1: "P", kVK_F2: "Q", kVK_F3: "R", kVK_F4: "S"]
    private static let numbered = [
        kVK_ForwardDelete: 3, kVK_PageUp: 5, kVK_PageDown: 6, kVK_F5: 15, kVK_F6: 17,
        kVK_F7: 18, kVK_F8: 19, kVK_F9: 20, kVK_F10: 21, kVK_F11: 23, kVK_F12: 24,
    ]

    private var modifiers: Int {
        let shift = flags.contains(.shift) ? 1 : 0
        let option = flags.contains(.option) ? 2 : 0
        return 1 + shift + option + (flags.contains(.control) ? 4 : 0)
    }

    private var sequence: PrismInput? {
        if let wordMotion { return .bytes(Array(wordMotion.utf8)) }
        if let letter = Self.cursor[code] ?? Self.function[code] {
            if modifiers > 1 { return .bytes(Array("\u{1b}[1;\(modifiers)\(letter)".utf8)) }
            if let final = Self.cursor[code]?.utf8.first { return .cursor(final) }
            return .bytes(Array("\u{1b}O\(letter)".utf8))
        }
        if let number = Self.numbered[code] {
            let suffix = modifiers > 1 ? ";\(modifiers)" : ""
            return .bytes(Array("\u{1b}[\(number)\(suffix)~".utf8))
        }
        return nil
    }

    private var text: String {
        switch code {
        case kVK_Tab: flags.contains(.shift) ? "\u{1b}[Z" : "\t"
        case kVK_Delete: "\u{7f}"
        case kVK_Return, kVK_ANSI_KeypadEnter: "\r"
        default: (usesMeta ? event.charactersIgnoringModifiers : event.characters) ?? ""
        }
    }

    var input: PrismInput? {
        if let sequence { return sequence }
        let value = text
        guard !value.isEmpty else { return nil }
        let prefix: [UInt8] = usesMeta ? [27] : []
        if flags.contains(.control), let control = Self.control(value) {
            return .bytes(prefix + [control])
        }
        return .bytes(prefix + value.utf8)
    }

    private static func control(_ characters: String) -> UInt8? {
        guard characters.utf8.count == 1, let ascii = characters.utf8.first else { return nil }
        switch ascii {
        case 32, 50: return 0
        case 63: return 127
        case 64...95, 97...122: return ascii & 31
        default: return nil
        }
    }
}
