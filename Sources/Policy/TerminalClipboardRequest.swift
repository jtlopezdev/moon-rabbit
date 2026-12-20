// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The host maps OSC 52 selections to one pasteboard. Only recognized
/// selectors may be echoed into a response to the child.
enum TerminalClipboardRequest: Equatable {
    case read(selection: String)
    case write(String)

    init?(_ text: String) {
        let fields = text.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false)
        guard fields.count == 2, fields[0].utf8.allSatisfy("cpsq01234567".utf8.contains)
        else { return nil }
        if fields[1] == "?" {
            self = .read(selection: fields[0].isEmpty ? "c" : String(fields[0]))
        } else {
            guard let data = Data(base64Encoded: String(fields[1])),
                data.base64EncodedString().utf8.elementsEqual(fields[1].utf8),
                let value = String(data: data, encoding: .utf8)
            else { return nil }
            self = .write(value)
        }
    }
}
