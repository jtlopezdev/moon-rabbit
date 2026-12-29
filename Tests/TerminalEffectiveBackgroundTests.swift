import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func focusingASplitUsesItsEffectiveColorEvenWhenItsBackingLayerIsClear() async throws {
        let app = try HostedCommandWindow(backgroundChangeFixture)
        defer { app.close() }
        let controller = app.controller
        let window = app.window
        let left = controller.terminal
        try app.split(.right)
        let right = controller.terminal
        let initial = window.backgroundColor
        left.translucentCellBackgrounds = true
        left.backgroundOpacity = 0.5
        left.send(txt: "color\n")
        let color = NSColor(srgbRed: 36 / 255, green: 104 / 255, blue: 172 / 255, alpha: 0.5)
        try await waitFor("the inactive pane to receive the shell background") {
            left.nativeBackgroundColor.usingColorSpace(.sRGB) == color
        }
        await drainTerminalCallbacks()
        #expect(window.firstResponder === right)
        #expect(window.backgroundColor == initial)
        #expect(left.layer?.backgroundColor?.alpha == 0)

        try #require(window.makeFirstResponder(left))
        #expect(window.backgroundColor.usingColorSpace(.sRGB) == color)
        try #require(window.makeFirstResponder(right))
        #expect(window.backgroundColor == initial)
    }

    @Test
    func onlyChangedRenderedBackgroundsReachAnOpenSession() async throws {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        let terminal = try #require(session.view as? LocalProcessTerminalView)
        session.installAppearance(theme: .moonRabbit)
        await drainTerminalCallbacks()
        var delivered: [CGColor] = []
        session.onEvent = { event in
            guard case .backgroundChanged = event else { return }
            let current = session.backgroundColor.cgColor
            #expect(current == terminal.layer?.backgroundColor)
            delivered.append(current)
        }
        defer { session.onEvent = nil }

        terminal.nativeBackgroundColor = .red
        terminal.nativeBackgroundColor = .red
        await drainTerminalCallbacks()
        #expect(delivered.count == 1)
        await queueRenderedBackgrounds(in: terminal)
        #expect(delivered.count == 3)
        // Reverse video still makes the foreground the displayed background.
        terminal.nativeForegroundColor = .blue
        #expect(session.backgroundColor.cgColor != delivered.last)
        session.close()
        session.close()
        await drainTerminalCallbacks()
        #expect(delivered.count == 3)
    }

    private func queueRenderedBackgrounds(in terminal: LocalProcessTerminalView) async {
        terminal.feed(text: "\u{1B}]11;#2468AC\u{7}")
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                terminal.feed(text: "\u{1B}]10;#FFFFFF\u{7}\u{1B}[?5h")
                continuation.resume()
            }
        }
        await drainTerminalCallbacks()
    }

    private var backgroundChangeFixture: ShellLaunchPlan {
        shellFixture(
            #"""
            IFS= read -r line || exit
            printf '\033]11;#2468AC\007'
            IFS= read -r line
            """#)
    }
}
