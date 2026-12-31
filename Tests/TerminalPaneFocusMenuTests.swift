@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func focusOtherPaneMenuRequiresASplitAndNoSheet() async throws {
        let (app, controller, window) = try AppFixture(.waitingForInput).openWindow()
        let left = controller.terminal
        let menu = try #require(app.application.mainMenu?.item(withTitle: "Window")?.submenu)
        let item = try #require(menu.item(withTitle: "Focus Other Pane"))

        menu.update()
        #expect(!item.isEnabled)
        let right = try app.splitRight(in: controller)
        try app.press(.focusOtherPane, in: window)
        #expect(window.firstResponder === left)

        let sheet = try blockInput(in: window, message: "Modal test")
        menu.update()
        #expect(!item.isEnabled && controller.terminal === left)
        window.endSheet(sheet)
        try await waitFor("the sheet to close") { window.attachedSheet == nil }
        try app.press(.focusOtherPane, in: window)
        #expect(window.firstResponder === right)
        menu.update()
        #expect(item.isEnabled)
    }
}
