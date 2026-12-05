// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

enum TerminalFileDrop {
    static func pasteText(for paths: [String]) -> String? {
        guard !paths.isEmpty else { return nil }
        var quotedPaths: [String] = []
        for path in paths {
            // Terminal paste can strip control bytes or interpret them as input.
            guard path.hasPrefix("/"),
                !path.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F })
            else { return nil }
            let escaped = path.unicodeScalars.split(
                separator: "'", omittingEmptySubsequences: false
            )
            .map(String.init)
            .joined(separator: "'\\''")
            quotedPaths.append("'" + escaped + "'")
        }
        return quotedPaths.joined(separator: " ")
    }
}
