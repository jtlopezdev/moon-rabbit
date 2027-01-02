// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// A palette index or a direct color. Default colors come from the renderer.
public enum LiveColor: Sendable, Equatable {
    case indexed(UInt8)
    case rgb(UInt8, UInt8, UInt8)

    // Consume the entire component group even when a channel is out of range.
    // A malformed RGB triplet must never turn into unrelated attributes.
    fileprivate static func extended(_ rest: inout ArraySlice<Int>) -> Self? {
        switch rest.popFirst() {
        case 5:
            return rest.popFirst().flatMap(UInt8.init(exactly:)).map(Self.indexed)
        case 2:
            let rgb = rest.prefix(3).compactMap(UInt8.init(exactly:))
            rest = rest.dropFirst(3)
            guard rgb.count == 3 else { return nil }
            return .rgb(rgb[0], rgb[1], rgb[2])
        default:
            return nil
        }
    }
}

// Cells under the same OSC 8 command can share one immutable destination.
// Independent commands with the same destination still compare by value.
final class LiveHyperlink: Sendable, Equatable {
    let destination: String

    init(_ destination: String) { self.destination = destination }

    static func == (lhs: LiveHyperlink, rhs: LiveHyperlink) -> Bool {
        lhs === rhs || lhs.destination == rhs.destination
    }
}

/// Graphic rendition applies to subsequent writes. A nil color uses the default.
public struct LiveStyle: Sendable, Equatable {
    // Rejoining wrapped rows copies every visible cell. Give Swift a
    // reference-free case for both kinds of unlinked text so those copies
    // can skip hyperlink retains. OSC 8 and SGR 4 still change independently.
    private enum Decoration: Sendable, Equatable {
        case plain
        case underlined
        case linked(LiveHyperlink, underline: Bool)

        init(link: LiveHyperlink?, underline: Bool) {
            if let link {
                self = .linked(link, underline: underline)
            } else {
                self = underline ? .underlined : .plain
            }
        }
    }

    private var decoration = Decoration.plain
    var link: LiveHyperlink? {
        get {
            guard case .linked(let value, _) = decoration else { return nil }
            return value
        }
        set { decoration = Decoration(link: newValue, underline: underline) }
    }

    /// OSC 8 destination at print time. This is untrusted metadata, never display text.
    public internal(set) var hyperlink: String? {
        get { link?.destination }
        set { link = newValue.map(LiveHyperlink.init) }
    }
    public internal(set) var foreground: LiveColor?
    public internal(set) var background: LiveColor?
    public internal(set) var bold = false
    public internal(set) var italic = false
    public internal(set) var underline: Bool {
        get {
            switch decoration {
            case .plain: return false
            case .underlined: return true
            case .linked(_, let value): return value
            }
        }
        set { decoration = Decoration(link: link, underline: newValue) }
    }
    public internal(set) var inverse = false
    public internal(set) var concealed = false

    public init() {}

    mutating func apply(_ parameters: [Int]) {
        var rest = parameters.isEmpty ? [0] : parameters[...]
        while let code = rest.popFirst() {
            switch code {
            case 38: foreground = LiveColor.extended(&rest) ?? foreground
            case 48: background = LiveColor.extended(&rest) ?? background
            case 58: _ = LiveColor.extended(&rest)  // No separate underline color.
            default: apply(code)
            }
        }
    }

    private mutating func apply(_ code: Int) {
        switch code {
        case 0: self = Self()
        case 1, 22: bold = code == 1
        case 3, 23: italic = code == 3
        case 4, 24: underline = code == 4
        default: applyDisplay(code)
        }
    }

    private mutating func applyDisplay(_ code: Int) {
        switch code {
        case 7, 27: inverse = code == 7
        case 8, 28: concealed = code == 8
        case 39: foreground = nil
        case 49: background = nil
        default: applyPalette(code)
        }
    }

    private mutating func applyPalette(_ code: Int) {
        switch code {
        case 30...37: foreground = .indexed(UInt8(code - 30))
        case 40...47: background = .indexed(UInt8(code - 40))
        case 90...97: foreground = .indexed(UInt8(code - 90 + 8))
        case 100...107: background = .indexed(UInt8(code - 100 + 8))
        default: break
        }
    }
}
