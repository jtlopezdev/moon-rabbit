// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

struct KittyNotificationAssembly {
    private struct Fields {
        let title: [UInt8]
        let body: [UInt8]

        func appending(_ fragment: KittyNotificationFragment) -> Self? {
            guard let text = fragment.text,
                title.count + body.count + text.count <= TerminalNotificationMessage.payloadLimit
            else { return nil }
            switch fragment.field {
            case .title: return Self(title: title + text, body: body)
            case .body: return Self(title: title, body: body + text)
            }
        }

        var message: TerminalNotificationMessage? {
            guard let title = Self.displayText(title), let body = Self.displayText(body)
            else { return nil }
            return TerminalNotificationMessage(title: title, body: body, promoteBody: true)
        }

        private static func displayText(_ bytes: [UInt8]) -> String? {
            guard let text = String(bytes: bytes, encoding: .utf8) else { return nil }
            let scalars = text.unicodeScalars.filter {
                $0.value == 0x0A || ($0.value >= 0x20 && !(0x7F...0x9F).contains($0.value))
            }
            return String(String.UnicodeScalarView(scalars))
        }
    }

    private struct Pending {
        let identifier: String?
        // Keep the ID through completion when a corrupt or oversized fragment discards the text.
        let fields: Fields?
    }

    private let pending: Pending?

    init() { pending = nil }
    private init(pending: Pending) { self.pending = pending }

    func receiving(_ payload: [UInt8]) -> (state: Self, message: TerminalNotificationMessage?) {
        guard let fragment = KittyNotificationFragment(payload) else { return (self, nil) }
        let fields: Fields? =
            if let pending, pending.identifier == fragment.identifier {
                pending.fields
            } else {
                Fields(title: [], body: [])
            }
        let updated = fields?.appending(fragment)
        if fragment.isComplete { return (Self(), updated?.message) }
        return (Self(pending: Pending(identifier: fragment.identifier, fields: updated)), nil)
    }
}
