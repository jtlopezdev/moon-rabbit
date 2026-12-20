// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// Check the range of the *next* continuation byte. On interruption the
/// caller emits one replacement for the valid prefix and reprocesses the
/// interrupting byte from ground. This preserves even an interrupting ESC.
struct LiveParserUTF8: Sendable {
    private var value: UInt32 = 0
    private var remaining = 0
    private var low: UInt8 = 0x80
    private var high: UInt8 = 0xbf

    var pending: Bool { remaining > 0 }

    func interrupted(by byte: UInt8) -> Bool {
        pending && !(low...high).contains(byte)
    }

    mutating func decode(_ byte: UInt8) -> [LiveToken] {
        if byte < 128 { return [.print(Unicode.Scalar(byte))] }
        if !pending { return start(byte) }
        low = 0x80
        high = 0xbf
        value = (value << 6) | UInt32(byte & 0x3f)
        remaining -= 1
        // In UTF-8 mode the C1 control range is neither a glyph nor an
        // alternative way to introduce terminal commands.
        guard !pending, value >= 0xa0, let scalar = Unicode.Scalar(value) else { return [] }
        return [.print(scalar)]
    }

    private mutating func start(_ byte: UInt8) -> [LiveToken] {
        switch byte {
        case 0xc2...0xdf:
            remaining = 1
            value = UInt32(byte & 0x1f)
        case 0xe0...0xef:
            remaining = 2
            value = UInt32(byte & 0x0f)
            low = byte == 0xe0 ? 0xa0 : 0x80
            high = byte == 0xed ? 0x9f : 0xbf
        case 0xf0...0xf4:
            remaining = 3
            value = UInt32(byte & 0x07)
            low = byte == 0xf0 ? 0x90 : 0x80
            high = byte == 0xf4 ? 0x8f : 0xbf
        default:
            return [.print("\u{fffd}")]
        }
        return []
    }
}
