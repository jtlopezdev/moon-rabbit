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
    case escape(UInt8)
    case csi(prefix: UInt8?, parameters: [Int], final: UInt8)
    case osc(LiveReport, bell: Bool)

    static func osc(code: Int, text: String, bell: Bool) -> Self {
        .osc(.text(code: code, text: text), bell: bell)
    }
}

/// Owns the incomplete instruction between reads. Neither a resize nor a
/// transport boundary ends a UTF-8 scalar or an escape sequence.
struct LiveParser: Sendable {
    private enum Phase: Sendable {
        case ground, escape, designation, csi, string
    }

    private var phase = Phase.ground
    private var utf8 = LiveParserUTF8()
    // nil means discard to the terminator. The rest of a rejected string
    // must never be reinterpreted as text or delivered as another command.
    private var payload: [UInt8]?
    private var kitty = false
    private var openStrings = [UInt8]()
    private var escaped = false

    mutating func accept(_ byte: UInt8) -> [LiveToken] {
        if utf8.interrupted(by: byte) {
            utf8 = LiveParserUTF8()
            return [.print("\u{fffd}")] + acceptByte(byte)
        }
        return acceptByte(byte)
    }

    mutating func finish() -> [LiveToken] {
        defer { self = Self() }
        return utf8.pending ? [.print("\u{fffd}")] : []
    }

    private mutating func acceptByte(_ byte: UInt8) -> [LiveToken] {
        if byte == 24 || byte == 26 {
            self = Self()
            return []
        }
        if phase != .string && (byte < 32 || byte == 127) { return control(byte) }
        return dispatch(byte)
    }

    private mutating func control(_ byte: UInt8) -> [LiveToken] {
        switch byte {
        case 0, 127: return []
        case 27:
            phase = .escape
            payload = nil
            return []
        default:
            // A control inside CSI executes immediately without ending CSI.
            return [.control(byte)]
        }
    }

    private mutating func dispatch(_ byte: UInt8) -> [LiveToken] {
        switch phase {
        case .ground: return utf8.decode(byte)
        case .escape: return escape(byte)
        case .csi: return csi(byte)
        case .designation:
            phase = byte >= 48 ? .ground : .designation
            return []
        case .string: return string(byte)
        }
    }

    private mutating func escape(_ byte: UInt8) -> [LiveToken] {
        switch byte {
        case 32...47:
            // Consume intermediate bytes and their final together, e.g. ESC ( B.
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
            return byte < 127 ? [.escape(byte)] : []
        }
        return []
    }

    private mutating func csi(_ byte: UInt8) -> [LiveToken] {
        if (64...126).contains(byte) {
            phase = .ground
            defer { payload = nil }
            return payload.flatMap { LiveToken.command($0, final: byte) }.map { [$0] } ?? []
        }
        if !(48...63).contains(byte) || payload?.count == 512 { payload = nil }
        payload?.append(byte)
        return []
    }

    private mutating func string(_ byte: UInt8) -> [LiveToken] {
        // At excessive nesting there is no reliable ending left. Stay
        // discarded until CAN, SUB or end of stream resets the parser.
        guard let current = openStrings.last else { return [] }
        if escaped && byte != 92 {
            payload = nil
            checkNestedString(byte)
        }
        if escaped && byte == 92 || current == 93 && byte == 7 {
            return endString(bell: byte == 7)
        }
        escaped = byte == 27
        if escaped { return [] }
        collect(byte)
        return []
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

    private mutating func endString(bell: Bool) -> [LiveToken] {
        escaped = false
        openStrings.removeLast()
        guard openStrings.isEmpty else { return [] }
        phase = .ground
        defer {
            payload = nil
            kitty = false
        }
        guard let payload else { return [] }
        if kitty { return [.osc(.kittyNotification(payload), bell: bell)] }
        guard let token = LiveToken.operatingSystemCommand(payload, bell: bell) else { return [] }
        return [token]
    }
}
