// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// Width policy for one extended grapheme cluster. Ambiguous-width symbols
/// occupy one column. Keep the cost of extending a cell bounded even if a
/// program emits a never-ending sequence of combining marks.
enum LiveGlyph {
    static func joins(_ scalar: Unicode.Scalar, to previous: String) -> Bool {
        guard !scalar.isASCII, !previous.isEmpty else { return false }
        guard previous.utf8.count + scalar.utf8.count <= 128 else { return false }
        var joined = previous
        joined.unicodeScalars.append(scalar)
        return joined.count == 1
    }

    static func width(_ text: String) -> Int {
        let scalars = text.unicodeScalars
        guard let base = scalars.first(where: isVisible) else { return 0 }
        if isWide(base.value) { return 2 }
        guard base.properties.isEmoji else { return 1 }
        if scalars.contains("\u{fe0e}") { return 1 }
        if base.properties.isEmojiPresentation { return 2 }
        let emoji = scalars.contains {
            $0 == "\u{fe0f}" || $0 == "\u{20e3}" || $0.properties.isEmojiModifier
        }
        return emoji ? 2 : 1
    }

    private static func isVisible(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .nonspacingMark, .enclosingMark, .format, .control: false
        default: !scalar.properties.isDefaultIgnorableCodePoint
        }
    }

    // CJK, Hangul and fullwidth forms, including supplementary ideographs.
    // Keep the ranges explicit so results don't depend on the current locale.
    private static func isWide(_ value: UInt32) -> Bool {
        switch value {
        case 0x1100...0x115f, 0x2329...0x232a, 0x2e80...0x303e,
            0x3040...0x3247, 0x3250...0x4dbf, 0x4e00...0xa4cf,
            0xa960...0xa97c, 0xac00...0xd7a3, 0xf900...0xfaff,
            0xfe10...0xfe19, 0xfe30...0xfe6f, 0xff01...0xff60, 0xffe0...0xffe6,
            0x16fe0...0x18dff, 0x1aff0...0x1b2ff, 0x1f200...0x1f251, 0x20000...0x3fffd:
            true
        default:
            false
        }
    }
}
