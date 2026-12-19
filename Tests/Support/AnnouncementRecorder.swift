// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKitTesting
import Testing

extension AnnouncementRecorder {
    func expectMessages(_ expected: [String], in host: AppKitHost) throws {
        // The window-specific list alone misses extra requests sent elsewhere.
        #expect(requestCount == expected.count)
        #expect(try messages(in: host) == expected)
    }
}
