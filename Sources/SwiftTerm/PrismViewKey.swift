// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    import AppKit
    import Carbon.HIToolbox

    struct PrismViewKey {
        let event: NSEvent
        let meta: Bool
        let application: Bool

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

        private var sequence: String? {
            if let letter = Self.cursor[code] ?? Self.function[code] {
                if modifiers > 1 { return "\u{1b}[1;\(modifiers)\(letter)" }
                let prefix = application || Self.function[code] != nil ? "O" : "["
                return "\u{1b}" + prefix + letter
            }
            if let number = Self.numbered[code] {
                let suffix = modifiers > 1 ? ";\(modifiers)" : ""
                return "\u{1b}[\(number)\(suffix)~"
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

        var bytes: [UInt8] {
            if let sequence = wordMotion ?? sequence { return Array(sequence.utf8) }
            let value = text
            guard !value.isEmpty else { return [] }
            let prefix: [UInt8] = usesMeta ? [27] : []
            if flags.contains(.control), let control = Self.control(value) {
                return prefix + [control]
            }
            return prefix + value.utf8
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
#endif
