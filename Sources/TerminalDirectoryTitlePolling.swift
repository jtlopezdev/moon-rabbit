// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
final class TerminalDirectoryTitlePolling {
    static let visible: @MainActor (NSWindow) -> Bool = { $0.occlusionState.contains(.visible) }
    private let wait: @MainActor () async throws -> Void
    let isUnoccluded: @MainActor (NSWindow) -> Bool
    private var task: Task<Void, Never>?

    init(
        wait: @escaping @MainActor () async throws -> Void = {
            try await Task.sleep(for: .seconds(1), tolerance: .milliseconds(250))
        },
        isUnoccluded: @escaping @MainActor (NSWindow) -> Bool = TerminalDirectoryTitlePolling
            .visible
    ) {
        self.wait = wait
        self.isUnoccluded = isUnoccluded
    }

    deinit { task?.cancel() }

    func start(_ refresh: @escaping @MainActor () -> Void) {
        guard task == nil else { return }
        task = Task { [weak self, wait] in
            defer {
                if !Task.isCancelled { self?.task = nil }
            }
            while !Task.isCancelled, (try? await wait()) != nil {
                guard !Task.isCancelled else { return }
                refresh()
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }
}
