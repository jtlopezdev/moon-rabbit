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

    // Keep the ID through completion when a corrupt or oversized fragment discards the text.
    private var identifier: String?
    private var fields: Fields? = Fields(title: [], body: [])

    func receiving(_ payload: [UInt8]) -> (state: Self, message: TerminalNotificationMessage?) {
        guard let fragment = KittyNotificationFragment(payload) else { return (self, nil) }
        var next = identifier == fragment.identifier ? self : Self()
        next.identifier = fragment.identifier
        next.fields = next.fields?.appending(fragment)
        if fragment.isComplete { return (Self(), next.fields?.message) }
        return (next, nil)
    }
}
