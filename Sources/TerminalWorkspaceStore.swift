// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

@MainActor
struct TerminalWorkspaceStore {
    private enum Entry {
        case missing
        case readable(TerminalWorkspaceSnapshot)
        case unreadable(NSObject)
    }

    private static let key = "terminalWorkspace"
    // Separate versions keep a downgrade from replacing a newer recovery layout.
    // When bumping the schema, migrate readable recovery layouts from earlier keys too.
    private static let recoveryKey =
        "terminalWorkspace.recovery.v\(TerminalWorkspaceSnapshot.currentVersion)"
    let defaults: UserDefaults

    private var current: Entry {
        guard let value = defaults.object(forKey: Self.key) as? NSObject else { return .missing }
        guard let snapshot = TerminalWorkspaceSnapshot(restoring: value as? Data) else {
            return .unreadable(value)
        }
        return .readable(snapshot)
    }

    func load() -> TerminalWorkspaceSnapshot? {
        switch current {
        case .missing: return nil
        case .readable(let snapshot): return snapshot
        case .unreadable(let original):
            guard let record = defaults.dictionary(forKey: Self.recoveryKey),
                original.isEqual(record["original"])
            else { return nil }
            return TerminalWorkspaceSnapshot(restoring: record["layout"] as? Data)
        }
    }

    func save(_ snapshot: TerminalWorkspaceSnapshot?) {
        let data: Data?
        do {
            data = try snapshot.map { try JSONEncoder().encode($0) }
        } catch {
            return
        }

        // Opening a folder can bypass load(), and the stored value can change before quit.
        switch current {
        case .missing, .readable:
            defaults.set(data, forKey: Self.key)
            defaults.removeObject(forKey: Self.recoveryKey)
        case .unreadable(let original):
            // Keep one working layout tied to the value a compatible build may still read.
            let record = data.map { ["original": original, "layout": $0] as [String: Any] }
            defaults.set(record, forKey: Self.recoveryKey)
        }
    }
}
