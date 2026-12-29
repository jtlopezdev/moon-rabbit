// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Network
import Sparkle
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func checkForUpdatesOffersTheReleaseFromTheFeed() async throws {
        let feed = try UpdateFeed(loopback: .any)
        defer { feed.listener.cancel() }
        try await waitFor("the loopback appcast to listen") { feed.listener.port != nil }
        let updater = try #require(TerminalUpdater(feedURL: feed.url, delegate: feed))
        let delegate = TerminalApplicationDelegate(launchPlan: shellFixture("IFS= read -r line")) {
            SwiftTermSession(frame: $0)
        }
        delegate.updater = updater
        let app = AppFixture(unlaunched: delegate)
        app.finishLaunching()
        defer { app.close() }

        let menu = try #require(app.application.mainMenu?.items.first?.submenu)
        let item = try #require(menu.item(withTitle: "Check for Updates…"))
        expectMenuLabel(item, role: .menuItem)
        #expect(item.keyEquivalent.isEmpty)
        menu.performActionForItem(at: menu.index(of: item))
        try await waitFor("Sparkle’s update window") { updateOffer(in: app.application) != nil }
        let offer = try #require(updateOffer(in: app.application))
        defer { alertButton("Remind Me Later", in: offer)?.performClick(nil) }
        #expect(textValues(in: offer).contains { $0.contains("99.9.9") })
    }

    @Test(arguments: [nil, ""] as [String?])
    func checkForUpdatesIsUnavailableWithoutAFeed(feed: String?) throws {
        let delegate = TerminalApplicationDelegate(
            launchPlan: shellFixture(""), defaults: AppFixture.isolatedDefaults(),
            makeSession: startupSession)
        delegate.updater = TerminalUpdater(feedURL: feed)
        let menu = delegate.makeApplicationMenu()
        #expect(menu.item(withTitle: "Check for Updates…") == nil)
    }
}

@MainActor
private func updateOffer(in application: NSApplication) -> NSView? {
    application.windows.lazy.filter(\.isVisible).compactMap(\.contentView)
        .first { alertButton("Install Update", in: $0) != nil }
}

@MainActor
private final class UpdateFeed: NSObject, SPUUpdaterDelegate {
    let listener: NWListener

    init(loopback port: NWEndpoint.Port) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "localhost", port: port)
        listener = try NWListener(using: parameters)
        super.init()
        listener.newConnectionHandler = Self.serve
        listener.start(queue: .main)
    }

    var url: String? {
        listener.port.map { "http://localhost:\($0.rawValue)/appcast.xml" }
    }

    func feedURLString(for updater: SPUUpdater) -> String? { url }

    nonisolated private static func serve(_ connection: NWConnection) {
        let xml = """
            <?xml version="1.0" encoding="utf-8"?>
            <rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
              <channel><title>Moon Rabbit</title>
                <item>
                  <title>Moon Rabbit 99.9.9</title>
                  <sparkle:version>999999</sparkle:version>
                  <sparkle:shortVersionString>99.9.9</sparkle:shortVersionString>
                  <enclosure url="https://example.invalid/test.dmg" length="1" type="application/octet-stream"/>
                </item>
              </channel>
            </rss>
            """
        let headers =
            "HTTP/1.1 200 OK\r\nContent-Length: \(xml.utf8.count)\r\nConnection: close\r\n\r\n"
        connection.start(queue: .main)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { _, _, _, _ in
            connection.send(
                content: Data((headers + xml).utf8),
                completion: .contentProcessed { _ in
                    connection.cancel()
                })
        }
    }
}
