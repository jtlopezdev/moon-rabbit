import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func focusOtherPaneMenuRequiresASplitAndNoSheet() async throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let left = controller.terminal
        let window = try #require(controller.window)
        let menu = try #require(app.application.mainMenu?.item(withTitle: "Window")?.submenu)
        let item = try #require(menu.item(withTitle: "Focus Other Pane"))

        menu.update()
        #expect(!item.isEnabled)
        let right = try app.splitRight(in: controller)
        try app.pressFocusPaneShortcut(in: window)
        #expect(window.firstResponder === left)

        let alert = NSAlert()
        alert.messageText = "Modal test"
        alert.beginSheetModal(for: window, completionHandler: nil)
        let sheet = try #require(window.attachedSheet)
        defer { if window.attachedSheet === sheet { window.endSheet(sheet) } }
        menu.update()
        #expect(!item.isEnabled && controller.terminal === left)
        window.endSheet(sheet)
        try await waitFor("the sheet to close") { window.attachedSheet == nil }
        try app.pressFocusPaneShortcut(in: window)
        #expect(window.firstResponder === right)
        menu.update()
        #expect(item.isEnabled)
    }
}

extension AppFixture {
    func pressFocusPaneShortcut(in window: NSWindow) throws {
        try press("O", keyCode: UInt16(kVK_ANSI_O), in: window, modifiers: [.command, .shift])
    }
}
