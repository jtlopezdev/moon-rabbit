// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

enum TerminalFolderRequest {
    static func localPath(for url: URL) -> String? {
        let host = url.host(percentEncoded: true)?.lowercased() ?? ""
        let encodedPath = url.path(percentEncoded: true)
        guard url.isFileURL, host.isEmpty || host == "localhost",
            !encodedPath.lowercased().contains("%2f"),
            let path = encodedPath.removingPercentEncoding,
            path.hasPrefix("/"), !path.utf8.contains(0)
        else { return nil }
        return path
    }

    static func distinctDirectories(_ paths: [String]) -> [String] {
        var seen = Set<String>()
        return paths.filter { seen.insert($0).inserted }
    }
}
