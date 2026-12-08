// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

struct KittyNotificationFragment {
    enum Field: String { case title, body }

    private static let metadataLimit = 1024
    private static let encodedLimit = 4096
    private static let identifierBytes = Set(
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-+.".utf8)
    static let payloadPrefixLimit = metadataLimit + 1 + encodedLimit

    let identifier: String?
    let field: Field
    let isComplete: Bool
    /// A valid header with invalid or oversized text invalidates this assembly.
    let text: [UInt8]?

    init?(_ payload: [UInt8]) {
        guard let separator = payload.prefix(Self.metadataLimit + 1).firstIndex(of: 0x3B),
            let metadata = String(bytes: payload[..<separator], encoding: .ascii)
        else { return nil }
        let values = Self.values(in: metadata)
        let identifier = values["i"].map { String($0) }
        guard let field = Field(rawValue: String(values["p"] ?? "title")),
            let isComplete = Self.flag(values["d"], defaultingTo: true),
            let encoded = Self.flag(values["e"], defaultingTo: false),
            identifier.map(Self.isValidIdentifier) != false
        else { return nil }
        self.identifier = identifier
        self.field = field
        self.isComplete = isComplete
        text = Self.decode(payload[(separator + 1)...], encoded: encoded)
    }

    private static func values(in metadata: String) -> [Substring: Substring] {
        let pairs = metadata.split(separator: ":").compactMap { entry -> (Substring, Substring)? in
            let pair = entry.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pair.count == 2 else { return nil }
            return (pair[0], pair[1])
        }
        return Dictionary(pairs, uniquingKeysWith: { _, last in last })
    }

    private static func flag(_ value: Substring?, defaultingTo fallback: Bool) -> Bool? {
        switch value {
        case nil: return fallback
        case "0": return false
        case "1": return true
        default: return nil
        }
    }

    private static func isValidIdentifier(_ identifier: String) -> Bool {
        (1...64).contains(identifier.utf8.count)
            && identifier.utf8.allSatisfy { identifierBytes.contains($0) }
    }

    private static func decode(_ bytes: ArraySlice<UInt8>, encoded: Bool) -> [UInt8]? {
        if encoded { return decodeBase64(bytes) }
        guard bytes.count <= TerminalNotificationMessage.payloadLimit,
            bytes.allSatisfy({ $0 >= 0x20 && $0 != 0x7F })
        else { return nil }
        return Array(bytes)
    }

    private static func decodeBase64(_ bytes: ArraySlice<UInt8>) -> [UInt8]? {
        let remainder = bytes.count % 4
        guard bytes.count <= encodedLimit, remainder != 1 else { return nil }
        var encoded = Data(bytes)
        if remainder != 0 { encoded.append(contentsOf: repeatElement(0x3D, count: 4 - remainder)) }
        return Data(base64Encoded: encoded).map(Array.init)
    }
}
