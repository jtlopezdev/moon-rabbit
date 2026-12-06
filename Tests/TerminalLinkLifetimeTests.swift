import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func liveLinkConfirmationRequiresTheOpenButton(approve: Bool) async throws {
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
        let button = try #require(linkAlertButton(approve ? "Open Link" : "Cancel", in: content))
        #expect(opened.isEmpty)
        button.performClick(nil)
        try await waitFor("the link confirmation to close") { window.attachedSheet == nil }
        await drainTerminalCallbacks()
        #expect(opened == (approve ? [target] : []))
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
        try #require(linkAlertButton("Open Link", in: content)).performClick(nil)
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
