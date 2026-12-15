import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    enum LinkAnswer: CaseIterable {
        case cancel, escape, open
    }

    @Test(arguments: LinkAnswer.allCases)
    func liveLinkConfirmationRequiresTheOpenButton(answer: LinkAnswer) async throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        let window = try #require(terminal.window)
        let target = try #require(URL(string: "moonrabbit-fixture://example/item"))
        var opened: [URL] = []
        terminal.activateLink(
            target.absoluteString, params: [:], isExplicit: true, open: { opened.append($0) })
        try await waitFor("the link confirmation to appear") { window.attachedSheet != nil }
        let sheet = try #require(window.attachedSheet)
        defer { if window.attachedSheet === sheet { window.endSheet(sheet) } }
        let content = try #require(sheet.contentView)
        let cancel = try accessibleAlertButton("Cancel", in: content)
        let open = try accessibleAlertButton("Open Link", in: content)
        #expect(sheet.defaultButtonCell?.controlView === cancel && open.keyEquivalent.isEmpty)
        #expect(opened.isEmpty)
        switch answer {
        case .cancel: cancel.performClick(nil)
        case .escape: try app.sendEscape(to: sheet)
        case .open: open.performClick(nil)
        }
        try await waitFor("the link confirmation to close") { window.attachedSheet == nil }
        await drainTerminalCallbacks()
        #expect(opened == (answer == .open ? [target] : []))
        #expect(window.accessibilityFocusedUIElement as? NSView === terminal)
    }

    @Test(arguments: [false, true])
    func returnDismissesTheLinkDestinationWithoutOpeningIt(blocked: Bool) async throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        let window = try #require(terminal.window)
        let prefix = blocked ? "/unqualified-" : "moonrabbit-fixture://example/"
        let target = prefix + String(repeating: "W", count: 500) + "end"
        var opened: [URL] = []
        terminal.activateLink(target, params: [:], isExplicit: true, open: { opened.append($0) })
        try await waitFor("the link destination to receive focus") {
            window.attachedSheet?.firstResponder is NSTextView
        }
        let sheet = try #require(window.attachedSheet)
        defer { if window.attachedSheet === sheet { window.endSheet(sheet) } }
        let text = try #require(sheet.firstResponder as? NSTextView)
        let content = try #require(sheet.contentView)
        try verifyLongDestination(target, label: "Link destination", in: content, app: app)
        let button = try accessibleAlertButton(blocked ? "OK" : "Cancel", in: content)
        #expect(sheet.defaultButtonCell?.controlView === button)
        try app.type("\r", keyCode: UInt16(kVK_Return), in: text)
        try await waitFor("Return to dismiss the link destination") { window.attachedSheet == nil }
        await drainTerminalCallbacks()
        #expect(opened.isEmpty)
        #expect(window.accessibilityFocusedUIElement as? NSView === terminal)
    }

    @Test
    func linkConfirmationSurvivesShellExitInRetainedScrollback() async throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let terminal = controller.terminal
        let target = try #require(URL(string: "moonrabbit-fixture://example/item"))
        var opened: [URL] = []
        terminal.activateLink(
            target.absoluteString, params: [:], isExplicit: true, open: { opened.append($0) })
        try await waitFor("the link confirmation to appear") { window.attachedSheet != nil }
        let sheet = try #require(window.attachedSheet)
        defer { if window.attachedSheet === sheet { window.endSheet(sheet) } }

        terminal.send(txt: "exit\n")
        try await waitFor("the shell to exit") { window.title == "Moon Rabbit — Shell exited" }
        try #require(window.attachedSheet === sheet)
        let content = try #require(sheet.contentView)
        try #require(alertButton("Open Link", in: content)).performClick(nil)
        try await waitFor("the confirmed target to open") { opened == [target] }
    }

    @Test(arguments: [false, true])
    func closingTheSessionDiscardsLinkConfirmation(visible: Bool) async throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        var opened: [URL] = []
        controller.terminal.activateLink(
            "moonrabbit-fixture://example/item", params: [:],
            isExplicit: true, open: { opened.append($0) })
        if visible {
            try await waitFor("the link confirmation to appear") { window.attachedSheet != nil }
        }

        controller.closeSession()
        controller.closeSession()
        await drainTerminalCallbacks()
        #expect(window.attachedSheet == nil)
        if let stale = window.attachedSheet {
            window.endSheet(stale, returnCode: .alertSecondButtonReturn)
        }
        await drainTerminalCallbacks()
        #expect(opened.isEmpty)
    }
}

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func explicitLinkClicksPreserveTheDestinationBytes(reverse: Bool) async throws {
        // Both OSC 8 payloads have the same cache slot on f109f0d.
        let base = "https://example.org/2063/"
        let paths = [base + "\u{e9}", base + "e\u{301}"]
        let targets = reverse ? Array(paths.reversed()) : paths
        let line = targets.map { "\u{1B}]8;id=x;\($0)\u{7}link\u{1B}]8;;\u{7}" }.joined()
        let app = AppFixture(shellFixture("printf '%s' '\(line)'; IFS= read -r line"))
        defer { app.close() }
        let terminal = try #require(
            app.delegate.controllers.first?.terminal as? SystemAppearanceTerminalView)
        try await waitFor("both explicit links") {
            terminal.visibleRowsText(0..<1) == ["linklink"]
        }
        try verifyLinkClicks(in: terminal, targets: targets)
    }

    private func verifyLinkClicks(in terminal: SystemAppearanceTerminalView, targets: [String])
        throws
    {
        let window = try #require(terminal.window)
        let cell = try #require(terminal.cellDimension)
        var requests: [TerminalLinkRequest] = []
        terminal.onLinkRequest = {
            requests.append($0)
            return true
        }
        for (index, target) in targets.enumerated() {
            let point = NSPoint(
                x: (CGFloat(4 * index) + 1.5) * cell.width,
                y: terminal.bounds.maxY - cell.height / 2)
            try #require(terminal.visibleRect.contains(point))
            let location = terminal.convert(point, to: nil)
            terminal.mouseDown(with: try linkClick(.leftMouseDown, at: location, in: window))
            try #require(requests.count == index)
            terminal.mouseUp(with: try linkClick(.leftMouseUp, at: location, in: window))
            try #require(requests.count == index + 1)
            let request = requests[index]
            #expect(request.isExplicit && request.params["id"] == "x")
            #expect(Array(request.link.utf8) == Array(target.utf8))
        }
    }
}
