import Testing

@testable import MoonRabbit

struct TerminalAttentionPresentationTests {
    @Test(arguments: [true, false])
    func splitNameMatchesTheNotifyingPane(isPrimary: Bool) {
        let sideBySide = TerminalAttentionPresentation(
            customTitle: nil,
            splitPosition: SplitDirection.right.panePositionLabel(isPrimary: isPrimary))
        let stacked = TerminalAttentionPresentation(
            customTitle: "Review",
            splitPosition: SplitDirection.below.panePositionLabel(isPrimary: isPrimary))
        let directory = "/private/repos/Moon Rabbit"
        let right = isPrimary ? "Moon Rabbit · Left pane" : "Moon Rabbit · Right pane"
        let below = isPrimary ? "Review · Top pane" : "Review · Bottom pane"
        #expect(sideBySide.notificationBody(directory: directory) == right)
        #expect(stacked.notificationBody(directory: directory) == below)
    }

    @Test
    func detachedPaneUsesOnlyItsOwnDirectoryOrTheTerminalFallback() {
        let detached = TerminalAttentionPresentation.detached
        #expect(detached.notificationBody(directory: "/private/repos/Project") == "Project")
        #expect(detached.notificationBody(directory: nil) == "Terminal")
        #expect(detached.notificationBody(directory: "/private/repos/\n") == "Terminal")
    }

    @Test
    func notificationSourceIsSingleLineAndBounded() {
        let unusable = TerminalAttentionPresentation(customTitle: "\n\u{202E}", splitPosition: nil)
        #expect(unusable.notificationBody(directory: "/private/repos/Project") == "Project")
        let longName = String(repeating: "界", count: 64)
        let long = TerminalAttentionPresentation(
            customTitle: longName + "beyond the limit", splitPosition: nil)
        #expect(long.notificationBody(directory: "/elsewhere") == longName)
        let multiline = TerminalAttentionPresentation(
            customTitle: "Review\n\u{2028}Me", splitPosition: nil)
        #expect(multiline.notificationBody(directory: nil) == "Review  Me")
    }

    @Test
    func dockBadgeShowsOnlyNonzeroCounts() {
        #expect(TerminalAttentionPresentation.dockBadgeLabel(blockedPaneCount: 0) == nil)
        #expect(TerminalAttentionPresentation.dockBadgeLabel(blockedPaneCount: 1) == "1")
        #expect(TerminalAttentionPresentation.dockBadgeLabel(blockedPaneCount: 12) == "12")
    }
}
