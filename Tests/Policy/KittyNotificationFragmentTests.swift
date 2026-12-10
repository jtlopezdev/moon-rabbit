// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MoonRabbit

struct KittyNotificationFragmentTests {
    @Test
    func base64FragmentsAcceptTheEncodedLimitAndRejectValidLongerText() throws {
        let bytes = Data(repeating: 0x78, count: 3072)
        let exact = bytes.base64EncodedString()
        try #require(exact.utf8.count == 4096)
        let fragment = try #require(KittyNotificationFragment(Array("e=1;\(exact)".utf8)))
        #expect(fragment.text == Array(bytes))

        let oversized = (bytes + Data([0x78])).base64EncodedString().prefix(4098)
        let rejected = try #require(KittyNotificationFragment(Array("e=1;\(oversized)".utf8)))
        #expect(rejected.text == nil)
    }
}
