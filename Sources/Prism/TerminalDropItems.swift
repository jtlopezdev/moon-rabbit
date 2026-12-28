// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
struct TerminalDropItems {
    let items: [TerminalDropItem]

    var immediateText: String? {
        var paths: [String] = []
        for item in items {
            guard case .file(let file) = item else { return nil }
            paths.append(file.path)
        }
        return TerminalFileDrop.pasteText(for: paths)
    }

    init(_ board: NSPasteboard) {
        // AppKit picks the first matching class for each item.
        let objects =
            board.readObjects(
                forClasses: [NSFilePromiseReceiver.self, NSURL.self],
                options: [.urlReadingFileURLsOnly: true]) ?? []
        items = objects.compactMap { object in
            if let receiver = object as? NSFilePromiseReceiver { return .promise(receiver) }
            guard let url = object as? URL, TerminalFileDrop.pasteText(for: [url.path]) != nil
            else { return nil }
            return .file(url)
        }
    }
}
