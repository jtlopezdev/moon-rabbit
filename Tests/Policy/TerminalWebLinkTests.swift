// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MoonRabbit

struct TerminalWebLinkTests {
    @Test
    func acceptsExplicitWebAddresses() {
        for address in [
            "http://localhost:3000/", "http://[::1]:8000/", "HTTPS://example.org/a%20b?x=1#anchor",
        ] {
            #expect(terminalWebURL(address)?.absoluteString == address)
        }
    }

    @Test
    func rejectsHiddenOrNonWebDestinations() {
        for address in [
            "file:///tmp/a", "custom://host", "https:///page", "example.org", "http:foo",
            "http://%20/", "https://a%2fb", "https://%65xample.org", "https://:p@b",
            "https://a@b", "http://x y", "http://a\u{202e}b", "http://a\u{7}b", "http://a/%zz",
        ] {
            #expect(terminalWebURL(address) == nil)
        }
    }
}
