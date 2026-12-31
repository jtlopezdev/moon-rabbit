@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func closingAForegroundJobRequiresApprovalAndLeavesTheOtherTabRunning() async throws {
        let presenter = ClosePresenterFixture()
        let (app, first, firstWindow) = try AppFixture(
            closeShell, closeConfirmation: presenter.confirmation
        ).openWindow()
        app.delegate.newWindowForTab(nil)
        let job = try #require(app.delegate.controllers.last)
        let jobWindow = try #require(job.window)
        try await startForegroundJob(in: job)

        jobWindow.performClose(nil)
        jobWindow.performClose(nil)
        #expect(presenter.prompts == [.close])
        #expect(app.delegate.requestTermination { _ in } == .terminateCancel)
        try presenter.takeReply()(false)
        #expect(job.terminal.process.running)
        #expect(app.delegate.controllers.count == 2)

        jobWindow.performClose(nil)
        try presenter.takeReply()(true)
        try await waitFor("approved tab close") { !job.terminal.process.running }
        #expect(app.delegate.controllers.count == 1)
        #expect(firstWindow.isVisible && first.terminal.process.running)
    }

    @Test(arguments: [false, true])
    func cancelDestructiveSheet(quit: Bool) async throws {
        let (app, controller, window) = try AppFixture(closeShell).openWindow()
        var reply: Bool?
        if quit {
            try await startForegroundJob(in: controller)
            #expect(app.delegate.requestTermination { reply = $0 } == .terminateLater)
        } else {
            try await controller.terminal.sendLine("block", until: controller.needsInput)
            window.performClose(nil)
        }
        let sheet = try #require(window.attachedSheet)
        try await eventually(sheet.isVisible, equals: true)
        let content = try #require(sheet.contentView)
        let action = try accessibleAlertButton(quit ? "Quit" : "Close", in: content)
        let cancel = try accessibleAlertButton("Cancel", in: content)
        #expect(action.hasDestructiveAction && !cancel.hasDestructiveAction)
        cancel.performClick(nil)
        try await eventually(quit ? reply != nil : window.attachedSheet == nil)
        #expect(reply == (quit ? false : nil))
        #expect(window.isVisible && controller.terminal.process.running)
    }

    @Test
    func processGroupProbeWithoutAnOpenPtyReturnsNoGroup() {
        let controller = TerminalWindowController()
        defer { controller.window?.close() }
        #expect(controller.terminal.process.foregroundJob()?.group == nil)
        #expect(!controller.requiresCloseConfirmation)
    }

    @Test(arguments: [true, false])
    func closeShortcutProtectsRunningJobs(focused: Bool) async throws {
        let presenter = ClosePresenterFixture()
        let fixture = AppFixture(closeShell, closeConfirmation: presenter.confirmation)
        let (app, controller, window) = try fixture.openWindow()
        let original = controller.terminal
        if !focused { try await eventually(controller.requiresCloseConfirmation, equals: false) }
        let split = try app.splitRight(in: controller)
        let (closed, kept) = focused ? (split.process, original) : (original.process, split)
        try await startForegroundJob(in: controller)
        if !focused { try #require(window.makeFirstResponder(original)) }
        try app.press(.close, in: window)
        if focused {
            try app.press(.close, in: window)
            #expect(presenter.prompts == [.closePane])
            let stale = try presenter.takeReply()
            stale(false)
            #expect(original.process.running && split.process.running)
            try app.press(.close, in: window)
            stale(true)
            #expect(split.process.running)
            try presenter.takeReply()(true)
        }
        if !focused { #expect(presenter.prompts.isEmpty) }
        try await eventually(closed.running, equals: false)
        #expect(window.isVisible && kept.process.running)
        #expect(controller.terminal === kept)
    }

    @Test(arguments: [false, true])
    func quitProtectsBothJobs(split: Bool) async throws {
        let presenter = ClosePresenterFixture()
        let fixture = AppFixture(closeShell, closeConfirmation: presenter.confirmation)
        let (app, first, window) = try fixture.openWindow()
        let original = first.terminal
        try await startForegroundJob(in: first)
        let other = try await addProtectedJob(in: app, original: first, split: split)
        var replies: [Bool] = []
        for _ in 0..<(split ? 1 : 2) {
            #expect(app.delegate.requestTermination { replies.append($0) } == .terminateLater)
        }
        #expect(presenter.prompts == [.quit(2)])
        let stale = try presenter.takeReply()
        stale(false)
        #expect(replies == [false])
        if split {
            try await closeBothPanes(
                window, in: app, presenter: presenter, panes: [original, other])
        } else {
            #expect(app.delegate.controllers.allSatisfy { $0.terminal.process.running })
            #expect(app.delegate.requestTermination { replies.append($0) } == .terminateLater)
            stale(true)
            #expect(replies == [false])
            try presenter.takeReply()(true)
            try await eventually(replies, equals: [false, true])
        }
    }

    private func addProtectedJob(
        in app: AppFixture, original: TerminalWindowController, split: Bool
    ) async throws -> PrismTerminalView {
        if split {
            let pane = try app.splitRight(in: original)
            try await startForegroundJob(in: original)
            return pane
        }
        app.delegate.newWindow(nil)
        let second = try #require(app.delegate.controllers.last)
        try await startForegroundJob(in: second)
        return second.terminal
    }

    private func closeBothPanes(
        _ window: NSWindow, in app: AppFixture, presenter: ClosePresenterFixture,
        panes: [PrismTerminalView]
    ) async throws {
        window.performClose(nil)
        #expect(presenter.prompts == [.quit(2), .closeTab])
        let processes = panes.map(\.process)
        #expect(window.isVisible && processes.allSatisfy { $0.running })
        try presenter.takeReply()(true)
        try await eventually(processes.allSatisfy { !$0.running }, equals: true)
        #expect(app.delegate.controllers.isEmpty)
    }

    var closeShell: ShellLaunchPlan {
        let script = #"""
            set -m
            printf 'shell-ready\n'
            while IFS= read -r action; do
                case "$action" in
                    work) /bin/sh -c 'printf "close-ready\n"; IFS= read -r line' ;;
                    block) printf '\033]7501;app=fixture-deploy:state=blocked\007' ;;
                esac
            done
            """#
        return ShellLaunchPlan(
            executable: "/bin/bash", arguments: ["--noprofile", "--norc", "-m", "-c", script],
            argumentZero: "bash",
            directory: "/private/tmp")
    }

    private func startForegroundJob(in controller: TerminalWindowController) async throws {
        controller.terminal.send(txt: "work\n")
        try await expectOutput("close-ready", in: controller.terminal.transcript)
        #expect(controller.requiresCloseConfirmation)
    }
}

@MainActor
final class ClosePresenterFixture {
    private(set) var prompts: [TerminalClosePrompt] = []
    private var reply: TerminalCloseConfirmation.Reply?

    lazy var confirmation = TerminalCloseConfirmation { [weak self] prompt, _, reply in
        self?.prompts.append(prompt)
        self?.reply = reply
    }

    func takeReply() throws -> TerminalCloseConfirmation.Reply {
        let pending = try #require(reply)
        reply = nil
        return pending
    }
}
