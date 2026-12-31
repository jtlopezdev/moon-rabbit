// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    enum LinkAnswer: CaseIterable {
        case cancel, escape, open, openAfterExit, closeImmediately, closeWhileVisible
    }

    @Test(arguments: LinkAnswer.allCases)
    func linkConfirmationFollowsSessionLifetime(answer: LinkAnswer) async throws {
        let (app, controller, window) = try AppFixture(.waitingForInput).openWindow()
        let terminal = controller.terminal
        try #require(terminal.window === window)
        let target = try #require(URL(string: "moonrabbit-fixture://example/item"))
        var opened: [URL] = []
        terminal.activateLink(
            target.absoluteString, params: [:], isExplicit: true, open: { opened.append($0) })
        if answer != .closeImmediately {
            try await waitFor("the link confirmation to appear") { window.attachedSheet != nil }
        }
        if answer == .closeImmediately || answer == .closeWhileVisible {
            return await closeLink(in: controller, window: window, opened: opened)
        }
        let sheet = try #require(window.attachedSheet)
        defer { if window.attachedSheet === sheet { window.endSheet(sheet) } }
        try await answerLink(answer, in: sheet, app: app, opened: opened)
        if answer == .openAfterExit {
            try await waitFor("the confirmed target to open") { opened == [target] }
            return
        }
        try await waitFor("the link confirmation to close") { window.attachedSheet == nil }
        await drainTerminalCallbacks()
        #expect(opened == (answer == .open ? [target] : []))
        #expect(window.accessibilityFocusedUIElement as? NSView === terminal)
    }

    @Test(arguments: [false, true])
    func returnDismissesTheLinkDestinationWithoutOpeningIt(blocked: Bool) async throws {
        let (app, terminal) = try AppFixture(.waitingForInput).openTerminal()
        let window = try #require(terminal.window)
        let prefix = blocked ? "/unqualified-" : "moonrabbit-fixture://example/"
        let target = prefix + String(repeating: "W", count: 500) + "end"
        var opened: [URL] = []
        terminal.activateLink(target, params: [:], isExplicit: true, open: { opened.append($0) })
        try await eventually(window.attachedSheet?.firstResponder is NSTextView)
        let sheet = try #require(window.attachedSheet)
        defer { if window.attachedSheet === sheet { window.endSheet(sheet) } }
        let text = try #require(sheet.firstResponder as? NSTextView)
        let content = try #require(sheet.contentView)
        try verifyLongDestination(target, label: "Link destination", in: content, app: app)
        let button = try accessibleAlertButton(blocked ? "OK" : "Cancel", in: content)
        #expect(sheet.defaultButtonCell?.controlView === button)
        try app.type(.enter, in: text)
        try await waitFor("Return to dismiss the link destination") { window.attachedSheet == nil }
        await drainTerminalCallbacks()
        #expect(opened.isEmpty)
        #expect(window.accessibilityFocusedUIElement as? NSView === terminal)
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
            try #require(window.attachedSheet === sheet)
            let content = try #require(sheet.contentView)
            try #require(alertButton("Open Link", in: content)).performClick(nil)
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
        // Both OSC 8 payloads have the same cache slot on f109f0d.
        let base = "https://example.org/2063/"
        let paths = [base + "\u{e9}", base + "e\u{301}"]
        let targets = reverse ? Array(paths.reversed()) : paths
        let line = targets.map { "\u{1B}]8;id=x;\($0)\u{7}link\u{1B}]8;;\u{7}" }.joined()
        let app = AppFixture(.prompt("'%s' '\(line)'")).scoped()
        let terminal = try #require(
            app.delegate.controllers.first?.terminal as? SystemAppearanceTerminalView)
        try await eventually(terminal.visibleRowsText(0..<1), equals: ["linklink"])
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
            terminal.mouseDown(with: try window.linkClick(.leftMouseDown, at: location))
            try #require(requests.count == index)
            terminal.mouseUp(with: try window.linkClick(.leftMouseUp, at: location))
            try #require(requests.count == index + 1)
            let request = requests[index]
            #expect(request.isExplicit && request.params["id"] == "x")
            #expect(Array(request.link.utf8) == Array(target.utf8))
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
        let app = AppFixture(fixture.plan) { frame in
            SwiftTermSession(frame: frame, openRelativeFile: { _, url in opened.append(url) })
        }
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        let window = try #require(terminal.window)
        try await eventually(terminal.visibleRowsText(0..<1), equals: [fixture.displayedLink])
        try cancelLink(press, in: terminal, window: window)
        await drainTerminalCallbacks()
        try #require(window.attachedSheet == nil)
        #expect(window.firstResponder === terminal)
        #expect(opened.isEmpty)
        try clickRelativeLink(in: terminal, window: window)
        try await cancelConfirmation(for: fixture.file, in: window)
        #expect(window.accessibilityFocusedUIElement as? NSView === terminal)
        #expect(opened.isEmpty)
    }

    private func cancelLink(
        _ press: CancelledLinkPress, in terminal: LocalProcessTerminalView, window: NSWindow
    ) throws {
        let link = try relativeLinkPoint(in: terminal)
        let blank = try relativeLinkPoint(in: terminal, row: 2)
        let start = press == .enterOnRelease ? blank : link
        let end = press == .enterOnRelease || press == .dragOutAndBack ? link : blank
        terminal.mouseDown(with: try window.linkClick(.leftMouseDown, at: start))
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
