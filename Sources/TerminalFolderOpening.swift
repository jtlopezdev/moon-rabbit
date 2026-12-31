// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Darwin
import Foundation

extension TerminalApplicationDelegate {
    @discardableResult
    func openTerminalFolders(_ urls: [URL], from defaultPlan: ShellLaunchPlan) -> Bool {
        let paths = urls.compactMap(TerminalFolderRequest.localPath).compactMap(
            directoryForOpenRequest)
        let directories = TerminalFolderRequest.distinctDirectories(paths)
        for directory in directories {
            openWindow(tabOf: nil, plan: defaultPlan.startingIn(directory))
        }
        return !directories.isEmpty
    }
}

private func directoryForOpenRequest(_ path: String) -> String? {
    var entry = stat()
    guard stat(path, &entry) == 0 else { return nil }
    let directory =
        (entry.st_mode & S_IFMT) == S_IFREG ? (path as NSString).deletingLastPathComponent : path
    guard let resolved = realpath(directory, nil) else { return nil }
    defer { free(resolved) }
    return String(validatingCString: resolved).flatMap { isUsableLocalDirectory($0) ? $0 : nil }
}

func isUsableLocalDirectory(_ path: String) -> Bool {
    guard path.hasPrefix("/"), !path.utf8.contains(0) else { return false }
    var isDirectory: ObjCBool = false
    return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
        && isDirectory.boolValue && access(path, X_OK) == 0
}
