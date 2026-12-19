// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import AppKitTesting
import Testing

extension AnnouncementRecorder {
    func expectMessages(
        _ expected: [String], in window: NSWindow, _ step: Comment? = nil,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let sent = snapshot(for: window)
        #expect(sent.requests.map(\.message) == expected, step, sourceLocation: sourceLocation)
        #expect(sent.otherCount == 0, step, sourceLocation: sourceLocation)
    }

    func expectMessages(
        _ expected: [String], in host: AppKitHost, sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        // Host validation can run window getters. Include any requests they trigger elsewhere.
        let recorded = try messages(in: host)
        let total = requestCount
        #expect(recorded == expected, sourceLocation: sourceLocation)
        #expect(total == expected.count, sourceLocation: sourceLocation)
    }
}
