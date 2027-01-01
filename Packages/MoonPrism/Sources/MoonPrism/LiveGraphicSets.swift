// Copyright (c) 2027 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// Designation changes a bank. SI and SO choose which bank prints ASCII.
/// Keep these settings with the terminal rendition, never in stored cells.
struct LiveGraphicSets: Sendable {
    enum Bank: UInt8, Sendable {
        case g0 = 40  // ESC (
        case g1 = 41  // ESC )
    }

    private var g0 = false
    private var g1 = false
    var shifted = false
    var active: Bool { shifted ? g1 : g0 }

    mutating func designate(_ bank: Bank, graphics: Bool) {
        switch bank {
        case .g0: g0 = graphics
        case .g1: g1 = graphics
        }
    }

    // DEC Special Graphics, 0x5f through 0x7e. The first entry is a blank.
    // Control pictures are visible symbols, never control instructions.
    private static let symbols = Array(" ◆▒␉␌␍␊°±␤␋┘┐┌└┼⎺⎻─⎼⎽├┤┴┬│≤≥π≠£·".unicodeScalars)

    func translate(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
        guard active, (0x5f...0x7e).contains(scalar.value) else { return scalar }
        return Self.symbols[Int(scalar.value - 0x5f)]
    }
}
