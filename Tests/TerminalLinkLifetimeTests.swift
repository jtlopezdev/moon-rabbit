// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Carbon.HIToolbox

@testable import MoonRabbit

extension TerminalWindowTests {
    enum LinkAnswer: CaseIterable {
        case cancel, escape, open, openAfterExit, closeImmediately, closeWhileVisible
    }

    @Test(arguments: LinkAnswer.allCases)
    func linkConfirmationFollowsSessionLifetime(answer: LinkAnswer) async throws {
        let target = try #require(URL(string: "https://example.org/item"))
        let link = "\u{1b}]8;;\(target.absoluteString)\u{7}item\u{1b}]8;;\u{7}"
        let (app, controller, window) = try AppFixture(.prompt("'%s' '\(link)'")).openWindow()
        let terminal = controller.terminal
        try #require(terminal.window === window)
        // Capture consent only after exec, when the child itself has printed the link.
        try await terminal.expectVisibleLine("item")
        var opened: [URL] = []
        terminal.session.links.open = { opened.append($0) }
        try #require(terminal.session.links.link(at: 2) == .labeled(target))
        try clickTerminalLink(in: terminal, window: window)
        if answer != .closeImmediately {
            try await eventually(window.attachedSheet?.isVisible == true)
        }
        if answer == .closeImmediately || answer == .closeWhileVisible {
            return await closeLink(in: controller, window: window, opened: opened)
        }
        let sheet = try #require(window.attachedSheet)
        defer { if window.attachedSheet === sheet { window.endSheet(sheet) } }
        try await answerLink(answer, in: sheet, app: app, opened: opened)
        try await waitFor("the link confirmation to finish") {
            window.attachedSheet == nil && !terminal.session.links.hasPendingConsent
        }
        #expect(opened == (answer == .open ? [target] : []))
        #expect(window.accessibilityFocusedUIElement as? NSView === terminal)
    }

    @Test(arguments: [false, true])
    func returnDismissesTheLinkDestinationWithoutOpeningIt(blocked: Bool) async throws {
        let (app, terminal) = try AppFixture(.waitingForInput).openTerminal()
        let window = try #require(terminal.window)
        let prefix = blocked ? "./unqualified-" : "https://example.org/"
        let target = prefix + String(repeating: "W", count: 500) + "end"
        var opened: [URL] = []
        terminal.session.links.open = { opened.append($0) }
        if blocked {
            terminal.feed(text: target)
            try #require(terminal.session.links.link(at: 2) == .path(target))
        } else {
            terminal.feed(text: "\u{1b}]8;;\(target)\u{7}item\u{1b}]8;;\u{7}")
            let url = try #require(URL(string: target))
            try #require(terminal.session.links.link(at: 2) == .labeled(url))
        }
        try clickTerminalLink(in: terminal, window: window)
        try await eventually(window.attachedSheet?.isVisible == true)
        let sheet = try #require(window.attachedSheet)
        defer { if window.attachedSheet === sheet { window.endSheet(sheet) } }
        try await dismissDestination(target, blocked: blocked, in: sheet, app: app)
        try await waitFor("Return to dismiss the link destination") { window.attachedSheet == nil }
        await drainTerminalCallbacks()
        #expect(opened.isEmpty)
        #expect(window.accessibilityFocusedUIElement as? NSView === terminal)
    }

    private func dismissDestination(
        _ target: String, blocked: Bool, in sheet: NSWindow, app: AppFixture
    ) async throws {
        let content = try #require(sheet.contentView)
        let button = try accessibleAlertButton(blocked ? "OK" : "Cancel", in: content)
        #expect(sheet.defaultButtonCell?.controlView === button)
        if blocked {
            #expect(textValues(in: content).contains("Relative file unavailable"))
            let enter = try app.keyEvent(
                "\r", keyCode: UInt16(kVK_Return), in: sheet, modifiers: [])
            app.application.sendEvent(enter)
        } else {
            try await eventually(sheet.firstResponder is NSTextView)
            let text = try #require(sheet.firstResponder as? NSTextView)
            try verifyLongDestination(target, label: "Link destination", in: content, app: app)
            try app.type(.enter, in: text)
        }
    }

    private func closeLink(
        in controller: TerminalWindowController, window: NSWindow, opened: @autoclosure () -> [URL]
    ) async {
        controller.closeSession()
        controller.closeSession()
        await drainTerminalCallbacks()
        #expect(window.attachedSheet == nil)
        if let stale = window.attachedSheet {
            window.endSheet(stale, returnCode: .alertSecondButtonReturn)
        }
        await drainTerminalCallbacks()
        #expect(opened().isEmpty)
    }

    private func answerLink(
        _ answer: LinkAnswer, in sheet: NSWindow, app: AppFixture, opened: @autoclosure () -> [URL]
    ) async throws {
        if answer == .openAfterExit {
            let (controller, window) = try app.firstWindow()
            try await controller.terminal.sendLine(
                "exit", until: window.title == "Moon Rabbit — Shell exited")
            // Prism retires consent on natural exit, even while the pane stays visible.
            try await eventually(window.attachedSheet == nil)
            #expect(!controller.terminal.session.links.hasPendingConsent)
            return
        }
        let content = try #require(sheet.contentView)
        let cancel = try accessibleAlertButton("Cancel", in: content)
        let open = try accessibleAlertButton("Open Link", in: content)
        #expect(sheet.defaultButtonCell?.controlView === cancel && open.keyEquivalent.isEmpty)
        #expect(opened().isEmpty)
        if answer == .escape {
            try app.sendEscape(to: sheet)
        } else {
            (answer == .open ? open : cancel).performClick(nil)
        }
    }

    @Test(arguments: [false, true])
    func explicitLinkClicksPreserveTheDestinationBytes(reverse: Bool) async throws {
        let base = "https://example.org/2063/"
        let raw = [base + "\u{e9}", base + "e\u{301}"]
        let escaped = [base + "%C3%A9", base + "e%CC%81"]
        let order = reverse ? [1, 0] : [0, 1]
        let targets = order.map { raw[$0] }
        let line = labeledLinks(targets)
        let app = AppFixture(.prompt("'%s' '\(line)'")).scoped()
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        try await terminal.expectVisibleLine("linklink")
        // Distinct UTF-8 spellings compare equal as Swift Strings. The adjacent
        // OSC 8 attributes must retain both, even when the URL policy rejects them.
        let attributed = terminal.attributedString()
        for (index, target) in targets.enumerated() {
            let attribute = attributed.attribute(
                .terminalHyperlink, at: 4 * index, effectiveRange: nil)
            let value = try #require(attribute as? String)
            #expect(value.utf8.elementsEqual(target.utf8))
        }
        let addresses = order.map { escaped[$0] }
        terminal.feed(text: "\r" + labeledLinks(addresses))
        try await verifyLinkClicks(in: terminal, targets: addresses)
    }

    private func labeledLinks(_ targets: [String]) -> String {
        targets.map { "\u{1B}]8;id=x;\($0)\u{7}link\u{1B}]8;;\u{7}" }.joined()
    }

    private func verifyLinkClicks(in terminal: PrismTerminalView, targets: [String]) async throws {
        let window = try #require(terminal.window)
        var opened = [URL]()
        terminal.session.links.open = { opened.append($0) }
        for (index, target) in targets.enumerated() {
            let position = 4 * index + 1
            let url = try #require(URL(string: target))
            try #require(terminal.session.links.link(at: position) == .labeled(url))
            try clickTerminalLink(in: terminal, window: window, at: position)
            try #require(opened.count == index)
            try await eventually(window.attachedSheet?.isVisible == true)
            let content = try #require(window.attachedSheet?.contentView)
            let label = try #require(firstSubview(TerminalTextLabel.self, in: content))
            #expect(label.stringValue.utf8.elementsEqual(target.utf8))
            try accessibleAlertButton("Open Link", in: content).performClick(nil)
            try await eventually(opened.count == index + 1 && window.attachedSheet == nil)
            #expect(opened[index].absoluteString.utf8.elementsEqual(target.utf8))
        }
    }
}

extension TerminalWindowTests {
    enum CancelledLinkPress: CaseIterable {
        case leave, dragAway, dragOutAndBack, enterOnRelease
    }

    @Test(arguments: CancelledLinkPress.allCases)
    func cancelledCommandClickLeavesTheLinkAndShellUntouched(_ press: CancelledLinkPress)
        async throws
    {
        let fixture = try RelativeFileFixture()
        defer { fixture.remove() }
        var opened: [URL] = []
        let app = AppFixture(fixture.plan)
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        terminal.session.links.open = { opened.append($0) }
        let window = try #require(terminal.window)
        try await eventually(terminal.visibleRowsText(0..<1), equals: [fixture.displayedLink])
        try cancelLink(press, in: terminal, window: window)
        await drainTerminalCallbacks()
        try #require(window.attachedSheet == nil)
        #expect(window.firstResponder === terminal)
        #expect(opened.isEmpty)
        try clickTerminalLink(in: terminal, window: window)
        try await cancelConfirmation(for: fixture.file, in: window)
        #expect(window.accessibilityFocusedUIElement as? NSView === terminal)
        #expect(opened.isEmpty)
    }

    private func cancelLink(
        _ press: CancelledLinkPress, in terminal: PrismTerminalView, window: NSWindow
    ) throws {
        let link = try linkPoint(in: terminal)
        let blank = terminal.convert(NSPoint(x: 25, y: 80), to: nil)
        let end = press == .enterOnRelease || press == .dragOutAndBack ? link : blank
        // A release entering from outside must not activate a link without a matching press.
        if press != .enterOnRelease {
            terminal.mouseDown(with: try window.linkClick(.leftMouseDown, at: link))
            try #require(terminal.linkPress != nil)
        }
        try #require(window.attachedSheet == nil)
        if press == .dragAway || press == .dragOutAndBack {
            terminal.mouseDragged(with: try window.linkClick(.leftMouseDragged, at: blank))
            try #require(window.attachedSheet == nil)
        }
        if press == .dragOutAndBack {
            terminal.mouseDragged(with: try window.linkClick(.leftMouseDragged, at: link))
            try #require(window.attachedSheet == nil)
        }
        terminal.mouseUp(with: try window.linkClick(.leftMouseUp, at: end))
        #expect(window.attachedSheet == nil)
    }

    private func cancelConfirmation(for file: URL, in window: NSWindow)
        async throws
    {
        try await waitFor("a subsequent click to offer the file") { window.attachedSheet != nil }
        let sheet = try #require(window.attachedSheet)
        defer { if window.attachedSheet === sheet { window.endSheet(sheet) } }
        try await waitFor("the file confirmation to become visible") { sheet.isVisible }
        let content = try #require(sheet.contentView)
        let text = staticTextValues(in: sheet)
        #expect(text.contains("Open this local file?"))
        #expect(text.contains("Resolved using the shell’s current folder."))
        #expect(text.contains(file.path))
        let open = try accessibleAlertButton("Open File", in: content)
        let cancel = try accessibleAlertButton("Cancel", in: content)
        #expect(open.keyEquivalent.isEmpty)
        try #require(sheet.defaultButtonCell?.controlView === cancel)
        cancel.performClick(nil)
        try await waitFor("the default action to cancel the sheet") { window.attachedSheet == nil }
        await drainTerminalCallbacks()
    }
}
