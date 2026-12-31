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
        expectPolicy(
            TerminalAttentionPresentation.detached.notificationBody,
            ("/private/repos/Project", "Project"), (nil, "Terminal"),
            ("/private/repos/\n", "Terminal"))
    }

    @Test
    func notificationSourceIsSingleLineAndBounded() {
        let longName = String(repeating: "界", count: 64)
        func source(_ title: String, _ directory: String?) -> String {
            TerminalAttentionPresentation(customTitle: title, splitPosition: nil)
                .notificationBody(directory: directory)
        }
        expectPolicy(
            source,
            (("\n\u{202E}", "/private/repos/Project"), "Project"),
            ((longName + "beyond the limit", "/elsewhere"), longName),
            (("Review\n\u{2028}Me", nil), "Review  Me"))
    }

    @Test
    func dockBadgeShowsOnlyNonzeroCounts() {
        expectPolicy(TerminalAttentionPresentation.dockBadgeLabel, (0, nil), (1, "1"), (12, "12"))
    }
}
