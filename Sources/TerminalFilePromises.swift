// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
final class TerminalFilePromises {
    static let draggedTypes = NSFilePromiseReceiver.readableDraggedTypes.map {
        NSPasteboard.PasteboardType($0)
    }
    private let queue = OperationQueue()
    private var folders: [URL: TerminalDropFolder] = [:]

    func receive(
        _ receivers: [NSFilePromiseReceiver], onFile: @escaping @MainActor (URL) -> Void
    ) -> Bool {
        guard let folder = try? TerminalDropFolder() else { return false }
        folders[folder.url] = folder
        for receiver in receivers {
            receiver.receivePromisedFiles(
                atDestination: folder.url, options: [:], operationQueue: queue
            ) {
                @Sendable [weak self] file, error in
                guard error == nil else { return }
                Task { @MainActor in
                    guard self?.folders[folder.url] != nil else { return }
                    onFile(file)
                }
            }
        }
        return true
    }

    func removeAll() {
        folders.removeAll()
    }
}

private final class TerminalDropFolder: Sendable {
    let url: URL

    init() throws {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "moon-rabbit-drop-" + UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        url = folder
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }
}
