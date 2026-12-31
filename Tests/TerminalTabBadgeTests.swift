// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKitTesting

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: TerminalTheme.allCases)
    func tabBadgesRenderTheSameMarksInEveryTheme(_ theme: TerminalTheme) throws {
        let badge = TerminalTabBadge(.needsInput(source: nil), theme: theme)
        let host = try AppKitHost(badge, size: NSSize(width: 14, height: 14)).scoped()
        try #require(try host.contentSize == NSSize(width: 14, height: 14))
        let image = host.byRole(.image)
        #expect(try image.read().name == "Needs Input")
        try expectMark(badge, pixels: .needsInput, label: "Needs Input")

        badge.update(.resultReady, theme: theme)
        #expect(try image.read().name == "Result Ready")
        try expectMark(badge, pixels: .resultReady, label: "Result Ready")

        badge.update(.needsInput(source: nil), theme: theme)
        #expect(try image.read().name == "Needs Input")
        try expectMark(badge, pixels: .needsInput, label: "Needs Input")
    }

    @Test(arguments: TerminalTheme.allCases)
    func newResultBadgeExposesItsMarkInEveryTheme(_ theme: TerminalTheme) throws {
        let result = TerminalTabBadge(.resultReady, theme: theme)
        try expectMark(result, pixels: .resultReady, label: "Result Ready")
        let host = try AppKitHost(result, size: NSSize(width: 14, height: 14)).scoped()
        try #require(try host.contentSize == NSSize(width: 14, height: 14))
        #expect(try host.byRole(.image).read().name == "Result Ready")
        try expectMark(result, pixels: .resultReady, label: "Result Ready")
    }

    func expectMark(
        _ badge: TerminalTabBadge, pixels: TerminalBadgePixels, label: String
    ) throws {
        let image = try #require(badge.image)
        #expect(badge.toolTip == label)
        #expect(badge.accessibilityRole() == .image)
        #expect(badge.accessibilityLabel() == label)
        #expect(image.accessibilityDescription == label)
        try expectPixels(image, pixels: pixels, label: label)
    }

    func expectPixels(_ image: NSImage, pixels: TerminalBadgePixels, label: String) throws {
        try #require(pixels.rows.count == 14)
        #expect(image.isTemplate)
        #expect(image.size == NSSize(width: 14, height: 14))
        for scale in [1, 2] {
            let side = 14 * scale
            let rendered = try bitmap(width: side, height: side) {
                NSGraphicsContext.current?.cgContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
                image.draw(in: NSRect(origin: .zero, size: image.size))
            }
            for y in 0..<side {
                let expected = pixels.rows[y / scale].flatMap {
                    Array(repeating: CGFloat($0 == "#" ? 1 : 0), count: scale)
                }
                let actual = (0..<side).compactMap { rendered.colorAt(x: $0, y: y)?.alphaComponent }
                try #require(actual == expected, "\(label) at \(scale)×, row \(y)")
            }
        }
    }

    @Test
    func dockBadgeCountsBlockedPanesWithoutDesktopNotifications() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        let dock = app.application.dockTile
        let previous = dock.badgeLabel
        defer {
            app.close()
            dock.badgeLabel = previous
        }
        let controller = try #require(app.delegate.controllers.first)
        let first = controller.terminal
        let second = try app.splitRight(in: controller)
        try await first.sendLine("done-with-blocked-child", until: dock.badgeLabel == "1")
        try await second.sendLine("blocked", until: dock.badgeLabel == "2")
        try await ProgramBadgeFixture.writeLine("notice-repeat-dock", in: second)
        await drainTerminalCallbacks()
        #expect(dock.badgeLabel == "2")
    }

    @Test
    func dockBadgeClearsAfterTheBlockedShellExitsOrItsWindowCloses() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        let dock = app.application.dockTile
        let previous = dock.badgeLabel
        defer {
            app.close()
            dock.badgeLabel = previous
        }
        let (controller, window) = try app.firstWindow()
        let other = try app.open(.newWindow, in: window)
        let otherWindow = try #require(other.window)
        try #require(otherWindow !== window)
        controller.terminal.send(txt: "blocked\n")
        try await other.terminal.sendLine("blocked", until: dock.badgeLabel == "2")
        try await controller.terminal.sendLine("exit", until: dock.badgeLabel == "1")
        otherWindow.close()
        #expect(dock.badgeLabel == nil)
        other.closeSession()
        await drainTerminalCallbacks()
        #expect(dock.badgeLabel == nil)
    }
}
