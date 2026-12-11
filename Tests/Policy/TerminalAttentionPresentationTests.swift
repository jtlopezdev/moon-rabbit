import Testing

@testable import MoonRabbit

struct TerminalAttentionPresentationTests {
    @Test(arguments: [true, false])
    func splitNameMatchesTheNotifyingPane(isPrimary: Bool) {
        let right = isPrimary ? "Moon Rabbit · Left pane" : "Moon Rabbit · Right pane"
        let below = isPrimary ? "Review · Top pane" : "Review · Bottom pane"
        #expect(
            TerminalAttentionPresentation.notificationBody(
                customTitle: nil, directory: "/private/repos/Moon Rabbit",
                splitPosition: SplitDirection.right.panePositionLabel(isPrimary: isPrimary))
                == right)
        #expect(
            TerminalAttentionPresentation.notificationBody(
                customTitle: "Review", directory: "/private/repos/Moon Rabbit",
                splitPosition: SplitDirection.below.panePositionLabel(isPrimary: isPrimary))
                == below)
    }

    @Test
    func notificationSourceFallsBackWhenNamesAreMissingOrUnusable() {
        #expect(
            TerminalAttentionPresentation.notificationBody(
                customTitle: "\n\u{202E}", directory: "/private/repos/Project", splitPosition: nil)
                == "Project")
        #expect(
            TerminalAttentionPresentation.notificationBody(
                customTitle: nil, directory: nil, splitPosition: nil) == "Terminal")
        #expect(
            TerminalAttentionPresentation.notificationBody(
                customTitle: nil, directory: "/private/repos/\n", splitPosition: nil) == "Terminal")
    }

    @Test
    func notificationSourceIsSingleLineAndBounded() {
        let longName = String(repeating: "界", count: 64)
        #expect(
            TerminalAttentionPresentation.notificationBody(
                customTitle: longName + "beyond the limit", directory: "/elsewhere",
                splitPosition: nil) == longName)
        #expect(
            TerminalAttentionPresentation.notificationBody(
                customTitle: "Review\n\u{2028}Me", directory: nil, splitPosition: nil)
                == "Review  Me")
    }

    @Test
    func dockBadgeShowsOnlyNonzeroCounts() {
        #expect(TerminalAttentionPresentation.dockBadgeLabel(blockedPaneCount: 0) == nil)
        #expect(TerminalAttentionPresentation.dockBadgeLabel(blockedPaneCount: 1) == "1")
        #expect(TerminalAttentionPresentation.dockBadgeLabel(blockedPaneCount: 12) == "12")
    }
}
