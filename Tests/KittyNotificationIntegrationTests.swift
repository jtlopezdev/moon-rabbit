import AppKit
import Testing
import UserNotifications

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func kittyReportsHonorRawAndDefaultKittenFramingAndReturnToTheSourcePane() async throws {
        let app = AppFixture(kittyNotificationShell)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let source = controller.terminal
        _ = try app.splitRight(in: controller)
        let probe = NotificationProbe()
        probe.active = true
        let center = probe.install(in: app)

        source.send(txt: "partial\n")
        try await expectKittyFence("Still assembling", observedBy: probe)
        #expect(probe.posted.count == 1)
        source.send(txt: "finish\n")
        try await expectKittyFence("Finished assembling", observedBy: probe)
        #expect(probe.posted.count == 4)
        #expect(
            probe.posted.contains { $0.content.title == "Raw ready" && $0.content.body.isEmpty })
        let request = try #require(probe.posted.first { $0.content.title == "Build completed" })
        #expect(request.content.body == "All tests passed; café")
        center.receive(
            action: UNNotificationDefaultActionIdentifier,
            paneID: request.content.userInfo["paneID"] as? String)
        #expect(window.firstResponder === source)
    }

    @Test
    func kittyAssembliesWithTheSameIDStayIndependentAcrossSplitPanes() async throws {
        let app = AppFixture(kittyNotificationShell)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let left = controller.terminal
        let right = try app.splitRight(in: controller)
        let probe = NotificationProbe()
        probe.install(in: app)

        left.send(txt: "start-Left\n")
        right.send(txt: "start-Right\n")
        try await expectKittyFence("Started Left", observedBy: probe)
        try await expectKittyFence("Started Right", observedBy: probe)
        #expect(probe.posted.count == 2)
        left.send(txt: "end-left\n")
        right.send(txt: "end-right\n")
        try await waitFor("the completed split notifications") { probe.posted.count >= 4 }
        let leftNotice = try #require(probe.posted.first { $0.content.title == "Left" })
        let rightNotice = try #require(probe.posted.first { $0.content.title == "Right" })
        #expect(leftNotice.content.body == "left" && rightNotice.content.body == "right")
        #expect(
            leftNotice.content.userInfo["paneID"] as? String != rightNotice.content.userInfo[
                "paneID"] as? String)
    }

    @Test(arguments: [true, false])
    func oversizedKittyFrameSuppressesItsMatchingCompletionAndRecovers(mainline: Bool) async throws
    {
        let app =
            mainline
            ? AppFixture(kittyNotificationShell, makeSession: startupSession)
            : AppFixture(kittyNotificationShell)
        defer { app.close() }
        let probe = NotificationProbe()
        probe.install(in: app)
        let controller = try #require(app.delegate.controllers.first)
        if mainline {
            controller.prism.sendText("oversized\n")
        } else {
            controller.terminal.send(txt: "oversized\n")
        }
        try await expectKittyFence("Oversize fence", observedBy: probe)
        #expect(probe.posted.map(\.content.title).sorted() == ["Next message", "Terminal"])
    }

    private func expectKittyFence(_ text: String, observedBy probe: NotificationProbe) async throws
    {
        try await waitFor(text) { probe.posted.contains { $0.content.body == text } }
        await drainTerminalCallbacks()
    }

    private var kittyNotificationShell: ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty -echo || exit 1
            while IFS= read -r input; do
                case "$input" in
                    partial)
                        printf '\033]99;i=kitten:d=0;\033\\'
                        printf '\033]99;i=kitten:e=1:d=0;QnVpbGQgY29tcGxldGVk\033\\'
                        printf '\033]9;Still assembling\007' ;;
                    finish)
                        printf '\033]99;i=kitten:p=body:e=1:d=0;QWxsIHRlc3RzIHBhc3NlZDsgY2Fmw6k=\033\\'
                        printf '\033]99;i=kitten;\033\\'
                        printf '\033]99;;Raw ready\007'
                        printf '\033]9;Finished assembling\007' ;;
                    start-*)
                        text=${input#start-}
                        printf '\033]99;i=shared:d=0;%s\007\033]9;Started %s\007' "$text" "$text" ;;
                    end-*)
                        printf '\033]99;i=shared:p=body;%s\007' "${input#end-}" ;;
                    oversized)
                        printf '\033]99;i=large:d=0;Earlier title\007'
                        printf '\033]99;i=large:d=0;%08000d\007' 0
                        printf '\033]99;i=large:p=body;Discard this tail\007'
                        printf '\033]99;i=large;Next message\007\033]9;Oversize fence\007' ;;
                esac
            done
            """#)
    }
}
