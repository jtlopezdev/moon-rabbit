// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// OSC 99 can split text between frames. Its host assembly needs the raw
/// prefix, including the first byte beyond its 1,024 + 1 + 4,096 byte bound.
public enum LiveReport: Sendable, Equatable {
    case text(code: Int, text: String)
    case kittyNotification([UInt8])
}

enum LiveToken: Sendable, Equatable {
    case print(Unicode.Scalar)
    case control(UInt8)
    case escape(UInt8, bank: LiveGraphicSets.Bank? = nil)
    case csi(prefix: UInt8?, parameters: [Int], final: UInt8, intermediate: UInt8? = nil)
    case osc(LiveReport, bell: Bool)

    static func osc(code: Int, text: String, bell: Bool) -> Self {
        .osc(.text(code: code, text: text), bell: bell)
    }
}

/// Owns the incomplete instruction between reads. Neither a resize nor a
/// transport boundary ends a UTF-8 scalar or an escape sequence.
struct LiveParser: Sendable {
    private enum Phase: Sendable {
        case ground, escape, designation, csi, modeQuery, string
    }

    private var phase = Phase.ground
    private var bank: LiveGraphicSets.Bank?
    private var utf8 = LiveParserUTF8()
    // nil means discard to the terminator. The rest of a rejected string
    // must never be reinterpreted as text or delivered as another command.
    private var payload: [UInt8]?
    private var kitty = false
    private var openStrings = [UInt8]()
    private var escaped = false

    // An ASCII byte interrupting UTF-8 must first emit a replacement glyph.
    var isGround: Bool { phase == .ground && !utf8.pending }

    // Each byte produces at most one token of its own. If it interrupts a
    // scalar, deliver the replacement first, then process the byte normally.
    mutating func accept(_ byte: UInt8, emit: (LiveToken) -> Void) {
        if utf8.interrupted(by: byte) {
            utf8 = LiveParserUTF8()
            emit(.print("\u{fffd}"))
        }
        if let token = acceptByte(byte) { emit(token) }
    }

    mutating func finish() -> LiveToken? {
        defer { self = Self() }
        return utf8.pending ? .print("\u{fffd}") : nil
    }

    private mutating func acceptByte(_ byte: UInt8) -> LiveToken? {
        if byte == 24 || byte == 26 {
            self = Self()
            return nil
        }
        if phase != .string && (byte < 32 || byte == 127) { return control(byte) }
        return dispatch(byte)
    }

    private mutating func control(_ byte: UInt8) -> LiveToken? {
        switch byte {
        case 0, 127: return nil
        case 27:
            phase = .escape
            payload = nil
            return nil
        default:
            // A control inside CSI executes immediately without ending CSI.
            return .control(byte)
        }
    }

    private mutating func dispatch(_ byte: UInt8) -> LiveToken? {
        switch phase {
        case .ground: return utf8.decode(byte)
        case .escape: return escape(byte)
        case .csi, .modeQuery: return csi(byte)
        case .designation: return designate(byte)
        case .string: return string(byte)
        }
    }

    private mutating func escape(_ byte: UInt8) -> LiveToken? {
        switch byte {
        case 32...47:
            bank = LiveGraphicSets.Bank(rawValue: byte)
            phase = .designation
        case 91:
            phase = .csi
            payload = []
        case 80, 88, 93, 94, 95:
            phase = .string
            openStrings.append(byte)
            escaped = false
            payload = byte == 93 ? [] : nil
        default:
            phase = .ground
            return byte < 127 ? .escape(byte) : nil
        }
        return nil
    }

    private mutating func designate(_ byte: UInt8) -> LiveToken? {
        // A second intermediate disqualifies the whole sequence, e.g. ESC ( % 0.
        guard byte >= 48 else {
            bank = nil
            return nil
        }
        phase = .ground
        guard let bank, byte == 48 || byte == 66 else { return nil }
        return .escape(byte, bank: bank)
    }

    private mutating func csi(_ byte: UInt8) -> LiveToken? {
        // The '$' intermediate ends the parameters. Only a final 'p' can
        // complete this request. Never reinterpret '$h' as a mode change.
        if byte == 36, phase == .csi {
            phase = .modeQuery
            return nil
        }
        if (64...126).contains(byte) {
            defer {
                phase = .ground
                payload = nil
            }
            guard let payload else { return nil }
            if phase == .modeQuery { return LiveToken.modeQuery(payload, final: byte) }
            return LiveToken.command(payload, final: byte)
        }
        if phase == .modeQuery || !(48...63).contains(byte) || payload?.count == 512 {
            payload = nil
        }
        payload?.append(byte)
        return nil
    }

    private mutating func string(_ byte: UInt8) -> LiveToken? {
        // At excessive nesting there is no reliable ending left. Stay
        // discarded until CAN, SUB or end of stream resets the parser.
        guard let current = openStrings.last else { return nil }
        if escaped && byte != 92 {
            payload = nil
            checkNestedString(byte)
        }
        if escaped && byte == 92 || current == 93 && byte == 7 {
            return endString(bell: byte == 7)
        }
        escaped = byte == 27
        if escaped { return nil }
        collect(byte)
        return nil
    }

    private mutating func collect(_ byte: UInt8) {
        guard let count = payload?.count else { return }
        if kitty {
            // One byte past the longest metadata, separator and encoded field
            // makes overflow observable without retaining the rest of the frame.
            if count < 1_024 + 1 + 4_096 + 1 { payload?.append(byte) }
        } else if count == 4096 {
            payload = nil
        } else if byte == 59, let payload, LiveToken.number(payload[...]) == 99 {
            kitty = true
            self.payload = []
        } else {
            payload?.append(byte)
        }
    }

    private mutating func checkNestedString(_ byte: UInt8) {
        switch byte {
        case 80, 88, 93, 94, 95:
            if openStrings.count == 16 { openStrings.removeAll() } else { openStrings.append(byte) }
        default: break
        }
    }

    private mutating func endString(bell: Bool) -> LiveToken? {
        escaped = false
        openStrings.removeLast()
        guard openStrings.isEmpty else { return nil }
        phase = .ground
        defer {
            payload = nil
            kitty = false
        }
        guard let payload else { return nil }
        if kitty { return .osc(.kittyNotification(payload), bell: bell) }
        return LiveToken.operatingSystemCommand(payload, bell: bell)
    }
}
