// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Only explicit web addresses may leave the terminal through this path.
/// In particular, a hyperlink cannot request a file or application launch.
func terminalWebURL(_ text: String) -> URL? {
    // Reject malformed input and disguised hosts. Escapes in the path and query are valid.
    guard let url = URL(string: text, encodingInvalidCharacters: false),
        let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
        let host = url.host(percentEncoded: true), !host.isEmpty, !host.contains("%"),
        url.user == nil, url.password == nil
    else { return nil }
    return url
}
