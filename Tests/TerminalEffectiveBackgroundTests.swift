import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func focusingASplitUsesItsEffectiveColorEvenWhenItsBackingLayerIsClear() async throws {
        let app = AppFixture(backgroundChangeFixture)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let left = controller.terminal
        let right = try app.splitRight(in: controller)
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
    func backgroundReportsIgnoreDuplicatesAndQueuedDeliveryAfterClose() async throws {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        let terminal = try #require(session.view as? LocalProcessTerminalView)
        session.installAppearance(theme: .moonRabbit)
        await drainTerminalCallbacks()
        var colors: [NSColor] = []
        session.onEvent = { event in
            if case .backgroundChanged = event { colors.append(session.backgroundColor) }
        }
        defer { session.onEvent = nil }

        terminal.nativeBackgroundColor = .red
        terminal.nativeBackgroundColor = .red
        await drainTerminalCallbacks()
        #expect(colors.count == 1)

        terminal.nativeBackgroundColor = .blue
        session.close()
        session.close()
        await drainTerminalCallbacks()
        #expect(colors.count == 1)
    }

    @Test
    func queuedBackgroundReportsMatchTheColorCommittedByTheRenderer() async throws {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        let terminal = try #require(session.view as? LocalProcessTerminalView)
        defer { session.close() }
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

        terminal.feed(text: "\u{1B}]11;#2468AC\u{7}")
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                terminal.feed(text: "\u{1B}]10;#FFFFFF\u{7}\u{1B}[?5h")
                continuation.resume()
            }
        }
        await drainTerminalCallbacks()
        #expect(delivered.count == 2)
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
