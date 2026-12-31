// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func focusingASplitUsesItsEffectiveColorEvenWhenItsBackingLayerIsClear() throws {
        let (app, controller, window) = try HostedCommandWindow(.waitingForInput).openWindow()
        let left = controller.terminal
        try app.split(.right)
        let right = controller.terminal
        let initial = window.backgroundColor
        left.wantsLayer = true
        left.layer?.backgroundColor = NSColor.clear.cgColor
        left.session.applyTheme(.mercuryMist)
        let color = left.backgroundColor.usingColorSpace(.sRGB)
        try #require(color != initial?.usingColorSpace(.sRGB))
        #expect(window.firstResponder === right)
        #expect(window.backgroundColor == initial)
        #expect(left.layer?.backgroundColor?.alpha == 0)

        try #require(window.makeFirstResponder(left))
        #expect(window.backgroundColor.usingColorSpace(.sRGB) == color)
        try #require(window.makeFirstResponder(right))
        #expect(window.backgroundColor == initial)
    }

    @Test
    func cellBackgroundsStayInTheGridAndLeaveTheWindowThemeAlone() async throws {
        let session = PrismSession.child()
        session.installAppearance(theme: .moonRabbit)
        session.launch(.waitingForInput)
        var changes = 0
        session.onEvent = { event in
            if case .backgroundChanged = event { changes += 1 }
        }
        let terminal = session.terminal
        let initial = session.backgroundColor
        terminal.feed(text: "\u{1b}[48;2;36;104;172mA\u{1b}[0mB")
        let color = NSColor(srgbRed: 36 / 255, green: 104 / 255, blue: 172 / 255, alpha: 1)
        #expect(try terminal.cellColor(.backgroundColor, at: 0) == color)
        try terminal.expectDefaultColors(at: 1, theme: .moonRabbit)
        #expect(changes == 0)
        terminal.feed(text: "\u{1b}]11;#2468AC\u{7}\u{1b}[7mC\u{1b}[0mD")
        await drainTerminalCallbacks()
        #expect(session.backgroundColor == initial)
        #expect(changes == 0)
        try terminal.expectDefaultColors(at: 3, theme: .moonRabbit)
        session.close()
        session.close()
        await drainTerminalCallbacks()
        #expect(changes == 0)
    }
}
