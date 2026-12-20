// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

enum Instruction {
    case print(UInt8)
    case move(CursorMotion)
    case margin(MarginChange)
    case edit(ScreenChange)
    case report
}

enum MarginChange {
    case enable, disable
    case right(Int)
}

enum CursorMotion {
    case carriageReturn, lineFeed
    case position(Int, Int)
}

enum ScreenChange {
    case erase, deleteTopRow, deleteCharacter
}

// The same physical edits can have different effects on the retained text.
enum LineAdvance: Equatable {
    case lineFeed
    case wrap(width: Int)
}

enum RowDeparture {
    case automaticScroll, explicitDeletion
}

/// Recognize just the trial grammar. Keep a bounded prefix even across long feeds.
enum Parser: Sendable {
    case ground, escape, csi
    case privateMode(Int)
    case number(Int)
    case separator(Int)
    case address(Int, Int)

    typealias Transition = (parser: Parser, instruction: Instruction?)

    func accepting(_ byte: UInt8) -> Transition? {
        switch self {
        case .ground: return groundByte(byte)
        case .escape, .csi: return controlByte(byte)
        case .privateMode(let value): return modeByte(byte, after: value)
        case .number(let value): return parameterByte(byte, after: value)
        case .separator, .address: return columnByte(byte)
        }
    }

    private func groundByte(_ byte: UInt8) -> Transition? {
        switch byte {
        case 32...126: return (.ground, .print(byte))
        case 10: return (.ground, .move(.lineFeed))
        case 13: return (.ground, .move(.carriageReturn))
        case 27: return (.escape, nil)
        default: return nil
        }
    }

    private func controlByte(_ byte: UInt8) -> Transition? {
        switch (self, byte) {
        case (.escape, UInt8(ascii: "[")): return (.csi, nil)
        case (.csi, UInt8(ascii: "?")): return (.privateMode(0), nil)
        case (.csi, _): return commandByte(byte)
        default: return nil
        }
    }

    private func modeByte(_ byte: UInt8, after value: Int) -> Transition? {
        switch (value, byte) {
        case (0, UInt8(ascii: "6")): return (.privateMode(6), nil)
        case (6, UInt8(ascii: "9")): return (.privateMode(69), nil)
        case (69, UInt8(ascii: "h")): return (.ground, .margin(.enable))
        case (69, UInt8(ascii: "l")): return (.ground, .margin(.disable))
        default: return nil
        }
    }

    private func commandByte(_ byte: UInt8) -> Transition? {
        switch byte {
        case 49...57: return (.number(Int(byte - 48)), nil)
        case UInt8(ascii: "H"): return (.ground, .move(.position(0, 0)))
        case UInt8(ascii: "M"): return (.ground, .edit(.deleteTopRow))
        case UInt8(ascii: "P"): return (.ground, .edit(.deleteCharacter))
        default: return nil
        }
    }

    private func parameterByte(_ byte: UInt8, after value: Int) -> Transition? {
        switch (value, byte) {
        case (_, 48...57): return append(byte, to: value).map { (.number($0), nil) }
        case (2, UInt8(ascii: "K")): return (.ground, .edit(.erase))
        case (6, UInt8(ascii: "n")): return (.ground, .report)
        case (_, UInt8(ascii: ";")): return (.separator(value), nil)
        default: return nil
        }
    }

    private func columnByte(_ byte: UInt8) -> Transition? {
        switch (self, byte) {
        case (.separator(let row), 49...57): return (.address(row, Int(byte - 48)), nil)
        case (.address(let row, let column), 48...57):
            return append(byte, to: column).map { (.address(row, $0), nil) }
        case (.address(let row, let column), UInt8(ascii: "H")):
            return (.ground, .move(.position(row - 1, column - 1)))
        case (.address(1, let column), UInt8(ascii: "s")):
            return (.ground, .margin(.right(column)))
        default: return nil
        }
    }

    private func append(_ byte: UInt8, to value: Int) -> Int? {
        let digit = Int(byte - 48)
        guard value <= (Int.max - digit) / 10 else { return nil }
        return value * 10 + digit
    }
}

// On a margin change, some terminals home and others preserve the position.
// Exact export requires an explicit position before relying on that cursor.
enum PositionRule: Sendable {
    case ordinary, positioned, requiresAddress

    func accepting(_ instruction: Instruction, wrapPending: Bool) -> Self? {
        guard self != .ordinary else { return .ordinary }
        switch instruction {
        case .move(.position): return .positioned
        case .margin(.right): return .requiresAddress
        case .margin: return wrapPending ? .requiresAddress : self
        default: return self == .requiresAddress ? nil : self
        }
    }
}
