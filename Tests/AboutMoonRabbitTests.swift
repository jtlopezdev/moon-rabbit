import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func aboutMoonRabbitShowsTheAppBuildRevision() throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let menus = try #require(app.application.mainMenu)
        let applicationMenu = try #require(menus.items.first?.submenu)
        let item = try #require(applicationMenu.item(withTitle: "About Moon Rabbit"))
        let windows = app.application.windows
        applicationMenu.performActionForItem(at: applicationMenu.index(of: item))
        let panel = try #require(
            app.application.windows.first { $0.isVisible && !windows.contains($0) })
        defer { panel.orderOut(nil) }

        let resource = try #require(
            Bundle.main.url(forResource: "MoonRabbitBuildRevision", withExtension: "txt"))
        let revision = try String(contentsOf: resource, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let content = try #require(panel.contentView)
        #expect(aboutText(in: content).contains { $0.contains("Source revision \(revision)") })
    }

    private func aboutText(in view: NSView) -> [String] {
        let own = (view as? NSTextField)?.stringValue ?? (view as? NSTextView)?.string
        return [own].compactMap { $0 } + view.subviews.flatMap(aboutText)
    }
}
