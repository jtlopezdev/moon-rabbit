// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import MoonPrism

typealias PrismInput = LiveInput
typealias PrismMouseSample = LiveMouseSample
typealias PrismMouseButton = LiveMouseSample.Button

typealias PrismWheelSample = LiveWheelSample

struct PrismWheelReceipt {
    let step: LiveWheelStep
    let admitted: Bool
    var observation: LiveObservation { .trackpad(step.sample, admitted: admitted) }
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
        guard modifiers == [.alt] else { return nil }
        switch code {
        case kVK_LeftArrow: return "\u{1b}b"
        case kVK_RightArrow: return "\u{1b}f"
        default: return nil
        }
    }

    private static let keys: [Int: LiveKey] = [
        kVK_UpArrow: .up, kVK_DownArrow: .down, kVK_RightArrow: .right, kVK_LeftArrow: .left,
        kVK_Home: .home, kVK_End: .end, kVK_ForwardDelete: .delete,
        kVK_PageUp: .pageUp, kVK_PageDown: .pageDown,
        kVK_F1: .f1, kVK_F2: .f2, kVK_F3: .f3, kVK_F4: .f4,
        kVK_F5: .f5, kVK_F6: .f6, kVK_F7: .f7, kVK_F8: .f8,
        kVK_F9: .f9, kVK_F10: .f10, kVK_F11: .f11, kVK_F12: .f12,
    ]

    private var modifiers: LiveKey.Modifiers { flags.terminalModifiers }

    private var sequence: PrismInput? {
        if let wordMotion { return .bytes(Array(wordMotion.utf8)) }
        return Self.keys[code].map { .key($0, modifiers: modifiers) }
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

extension NSEvent.ModifierFlags {
    var terminalModifiers: LiveKey.Modifiers {
        var result = LiveKey.Modifiers()
        if contains(.shift) { result.insert(.shift) }
        if contains(.option) { result.insert(.alt) }
        if contains(.control) { result.insert(.control) }
        return result
    }
}
