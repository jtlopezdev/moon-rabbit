// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

enum TerminalDropItem {
    case file(URL)
    case promise(NSFilePromiseReceiver)
}

@MainActor
final class TerminalFilePromises {
    static let draggedTypes = NSFilePromiseReceiver.readableDraggedTypes.map {
        NSPasteboard.PasteboardType($0)
    }
    private let queue = OperationQueue()
    private var pending: [URL: @MainActor ([URL]) -> Bool] = [:]
    private var retained: [TerminalDropFolder] = []

    func receive(
        _ items: [TerminalDropItem], onFiles: @escaping @MainActor ([URL]) -> Bool
    ) -> Bool {
        guard let folder = try? TerminalDropFolder(itemCount: items.count) else { return false }
        // The session owns the delivery. A late writer only needs its staging folder.
        pending[folder.url] = onFiles
        let reception = TerminalDropReception(folder: folder) { [weak self] folder in
            guard let self, let paste = self.pending.removeValue(forKey: folder.url) else { return }
            if folder.deliver(to: paste) { self.retained.append(folder) }
        }
        for (index, item) in items.enumerated() {
            reception.receive(item, at: index, on: queue)
        }
        return true
    }

    func removeAll() {
        pending.removeAll()
        retained.removeAll()
    }
}

// A receiver can call its reader more than once. Commit the ordered batch only
// when AppKit releases every reader and all queued results have been recorded.
private final class TerminalDropReception: Sendable {
    let folder: TerminalDropFolder
    let finish: @MainActor @Sendable (TerminalDropFolder) -> Void

    init(
        folder: TerminalDropFolder,
        finish: @escaping @MainActor @Sendable (TerminalDropFolder) -> Void
    ) {
        self.folder = folder
        self.finish = finish
    }

    @MainActor
    func receive(_ item: TerminalDropItem, at index: Int, on queue: OperationQueue) {
        switch item {
        case .file(let url):
            folder.add(url, at: index)
        case .promise(let receiver):
            receiver.receivePromisedFiles(
                atDestination: folder.url, options: [:], operationQueue: queue
            ) { @Sendable [self] file, error in
                guard error == nil else { return }
                Task { @MainActor in
                    self.folder.addPromisedFile(file, at: index)
                }
            }
        }
    }

    deinit {
        Task { @MainActor [folder, finish] in finish(folder) }
    }
}

@MainActor
private final class TerminalDropFolder {
    let url: URL
    private var results: [[(file: URL, entry: String?)]]

    init(itemCount: Int) throws {
        let folder = FileManager.default.temporaryDirectory
            .resolvingSymlinksInPath()
            .appending(path: "moon-rabbit-drop-" + UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        url = folder
        results = Array(repeating: [], count: itemCount)
    }

    func add(_ file: URL, at index: Int) {
        results[index].append((file, nil))
    }

    func addPromisedFile(_ file: URL, at index: Int) {
        guard file.isFileURL, let entry = stagedEntryName(for: file),
            TerminalFileDrop.pasteText(for: [file.path]) != nil
        else { return }
        results[index].append((file, entry))
    }

    func deliver(to paste: @MainActor ([URL]) -> Bool) -> Bool {
        // A promised file can disappear while other items are still being written.
        let files = results.joined().filter {
            $0.entry == nil || FileManager.default.fileExists(atPath: $0.file.path)
        }
        defer { results.removeAll() }
        guard !files.isEmpty, paste(files.map(\.file)) else { return false }
        let retained = Set(files.compactMap(\.entry))
        guard !retained.isEmpty else { return false }
        removeUnpastedFiles(preserving: retained)
        return true
    }

    private func stagedEntryName(for file: URL) -> String? {
        // The shell receives the original path, which may depend on a component removed by "..".
        let components = file.pathComponents
        guard !components.contains("..") else { return nil }
        let path = components.filter { $0 != "." }
        let destination = url.pathComponents
        if path.starts(with: destination) {
            return path.dropFirst(destination.count).first
        }

        // Resolve the path to the staging directory and keep the first entry below it.
        var ancestor = URL(filePath: "/", directoryHint: .isDirectory)
        for name in path.dropFirst() {
            if ancestor.resolvingSymlinksInPath().pathComponents == destination { return name }
            ancestor.append(component: name, directoryHint: .isDirectory)
        }
        return nil
    }

    private func removeUnpastedFiles(preserving pastedEntries: Set<String>) {
        guard
            let entries = try? FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: nil)
        else { return }
        // Resolve pasted paths at cleanup so a replacement at the same path is kept.
        let identities = pastedEntries.compactMap { dropEntryIdentity(at: url.appending(path: $0)) }
        let preserved = identities.count == pastedEntries.count ? Set(identities) : nil
        for entry in entries
        where TerminalFileDrop.shouldRemove(dropEntryIdentity(at: entry), preserving: preserved) {
            try? FileManager.default.removeItem(at: entry)
        }
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }
}

private func dropEntryIdentity(at url: URL) -> TerminalFileDrop.EntryIdentity? {
    guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
        let volume = attributes[.systemNumber] as? NSNumber,
        let file = attributes[.systemFileNumber] as? NSNumber
    else { return nil }
    return .init(volume: volume.uint64Value, file: file.uint64Value)
}
