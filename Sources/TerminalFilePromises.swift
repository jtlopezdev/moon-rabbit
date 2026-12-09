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
        _ receivers: [NSFilePromiseReceiver], onFile: @escaping @MainActor (URL) -> Bool
    ) -> Bool {
        guard let folder = try? TerminalDropFolder() else { return false }
        folders[folder.url] = folder
        let reception = TerminalDropReception(folder: folder) { [weak self] folder in
            self?.finishReceiving(folder)
        }
        for receiver in receivers {
            receiver.receivePromisedFiles(
                atDestination: folder.url, options: [:], operationQueue: queue
            ) {
                @Sendable [weak self, reception] file, error in
                guard error == nil else { return }
                Task { @MainActor in
                    let folder = reception.folder
                    guard self?.folders[folder.url] != nil else { return }
                    folder.deliver(file, onFile: onFile)
                }
            }
        }
        return true
    }

    private func finishReceiving(_ folder: TerminalDropFolder) {
        guard folder.hasPastedFiles else {
            folders.removeValue(forKey: folder.url)
            return
        }
        folder.removeUnpastedFiles()
    }

    func removeAll() {
        folders.removeAll()
    }
}

// AppKit shares a destination across all receivers in one drag. Hold it until
// the last reader and queued delivery release it, including on failure or close.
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

    deinit {
        Task { @MainActor [folder, finish] in finish(folder) }
    }
}

@MainActor
private final class TerminalDropFolder {
    let url: URL
    private var pastedEntries: Set<String> = []
    var hasPastedFiles: Bool { !pastedEntries.isEmpty }

    init() throws {
        let folder = FileManager.default.temporaryDirectory
            .resolvingSymlinksInPath()
            .appending(path: "moon-rabbit-drop-" + UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        url = folder
    }

    func deliver(_ file: URL, onFile: @MainActor (URL) -> Bool) {
        guard file.isFileURL, let name = stagedEntryName(for: file), onFile(file)
        else { return }
        pastedEntries.insert(name)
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

    func removeUnpastedFiles() {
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
