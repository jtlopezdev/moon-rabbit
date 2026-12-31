// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKitTesting

@testable import MoonRabbit

extension TerminalHostedAccessibilityTests {
    @Test
    func hostedCopyActivityDecisions() throws {
        let activity = TerminalCopyActivity(
            defaults: privateDefaults().defaults, pasteboard: privatePasteboard())
        activity.isPaused = false
        try exerciseCopyDecisions(activity)
    }

    private func withAlerts(_ body: (NSWindow, HostedAlerts) throws -> Void) throws {
        let window = NSWindow(
            contentRect: TerminalWindow.defaultContentRect, styleMask: .titled,
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let owner = try PreparedWindow(window)
        defer { owner.host.close() }
        try body(window, HostedAlerts(owner: owner))
    }

    private func exerciseCopyDecisions(_ activity: TerminalCopyActivity) throws {
        try withAlerts { window, alerts in
            activity.record(.writeAccepted)
            for (paused, choice) in [(false, 1), (true, 0), (true, 1), (false, 0), (false, 2)] {
                activity.present(in: window, using: alerts.capture)
                let request = try alerts.take()
                try checkCopyRequest(request, paused: paused)
                try request.respond(at: choice)
                #expect(activity.isPaused == (choice == 1 ? !paused : paused))
                #expect(activity.count(.writeAccepted) == (choice == 2 ? 0 : 1))
                #expect(!alerts.pending)
            }
        }
    }

    private func checkCopyRequest(_ request: PreparedWindow.AlertRequest, paused: Bool) throws {
        #expect(request.message == (paused ? "Counting is paused" : "Counting is on"))
        #expect(request.informativeText.contains("Writes accepted  1"))
        #expect(request.escapeResponse == .alertFirstButtonReturn)
        let buttons = request.buttons
        let toggle = paused ? "Resume Counting" : "Pause Counting"
        try #require(buttons.map(\.title) == ["Done", toggle, "Reset Counts"])
        #expect(buttons.allSatisfy { $0.enabled })
        #expect(buttons[0].isDefault && buttons[2].destructive)
    }

    @Test
    func hostedLateApprovalLeavesTheNextPromptPending() throws {
        try withAlerts(checkLateApproval)
        try withAlerts { window, host in
            weak var owner: TerminalConsent?
            var replies: [Bool] = []
            do {
                let consent = TerminalConsent()
                owner = consent
                consent.requestClipboard("Read?", button: "Allow", in: window, using: host.capture)
                {
                    replies.append($0)
                }
            }
            #expect(owner == nil && replies.isEmpty)
            try host.take().respond(at: 0)
            #expect(replies == [false])
        }
    }

    private func checkLateApproval(_ window: NSWindow, _ host: HostedAlerts) throws {
        let consent = TerminalConsent()
        var approvals = [Bool]()
        for dismiss in [false, true] {
            approvals.removeAll()
            func request() throws -> PreparedWindow.AlertRequest {
                consent.requestClipboard("Read?", button: "Allow", in: window, using: host.capture)
                {
                    approvals.append($0)
                }
                return try host.take()
            }
            let earlier = try request()
            #expect(consent.hasPendingConsent && approvals.isEmpty)
            if dismiss {
                consent.dismissConsent()
                #expect(!consent.hasPendingConsent && approvals.isEmpty)
            }
            let later = try request()
            try earlier.respond(at: 0)
            #expect(approvals == [false] && consent.hasPendingConsent)
            try later.respond(at: 0)
            #expect(approvals == [false, true] && !consent.hasPendingConsent)
        }
    }

    @Test
    func hostedClipboardDenialsPreserveTheBoardAndShellInput() async throws {
        let fixture = try HostedTerminal(setup: Self.clipboardScript).scoped()
        let board = privatePasteboard()
        try #require(board.setString("dummy\n", forType: .string))
        let before = HostedPasteboardState(board)
        let session = try #require(fixture.left.terminal.fileSession)
        let alerts = HostedAlerts(owner: fixture.prepared)
        session.terminal.clipboard = board
        session.clipboard = PrismClipboard(session: session, present: alerts.capture) {
            [weak window = fixture.window] in $0 === window
        }
        defer { session.clipboard.deactivate() }
        try await fixture.waitForOutput("latest line")
        session.terminal.paste(nil)
        try alerts.decline("Paste this text?", action: "Paste")
        try fixture.enter("x", in: fixture.left)
        try await fixture.waitForOutput("paste cancelled")
        try fixture.enter("query", in: fixture.left)
        try await waitFor("clipboard read prompt") { alerts.pending }
        try alerts.decline("Let this session read the clipboard?", action: "Allow Once")
        try fixture.enter("x", in: fixture.left)
        try await fixture.waitForOutput("read cancelled")
        try await fixture.submit("after", to: fixture.left, expecting: ["after"])
        #expect(!alerts.pending && HostedPasteboardState(board) == before)
    }

    // Consume the next input before the fixture's echo loop can replay an OSC 52 reply.
    private static let clipboardScript = #"""
        IFS= read -r first && [ "$first" = x ] || exit 2
        echo 'paste cancelled'
        IFS= read -r query && [ "$query" = query ] || exit 3
        printf '\033]52;p;?\033\\'
        IFS= read -r second && [ "$second" = x ] || exit 4
        echo 'read cancelled'
        """#
}

@MainActor
private final class HostedAlerts {
    private let owner: PreparedWindow
    private var requests: [Result<PreparedWindow.AlertRequest, Error>] = []
    var pending: Bool { !requests.isEmpty }

    init(owner: PreparedWindow) {
        self.owner = owner
    }

    func capture(
        _ alert: NSAlert, window: NSWindow, escape: NSApplication.ModalResponse,
        completion: @escaping @MainActor (NSApplication.ModalResponse) -> Void
    ) {
        let request = Result {
            try owner.captureAlert(
                alert, for: window, escapeResponse: escape, completion: completion)
        }
        requests.append(request)
    }

    func take() throws -> PreparedWindow.AlertRequest {
        try #require(requests.count == 1)
        return try requests.removeFirst().get()
    }

    func decline(_ message: String, action: String) throws {
        let request = try take()
        #expect(request.message == message)
        #expect(request.escapeResponse == .alertSecondButtonReturn)
        try #require(request.buttons.map(\.title) == [action, "Cancel"])
        #expect(request.buttons.allSatisfy { $0.enabled })
        #expect(!request.buttons[0].isDefault && request.buttons[1].isDefault)
        try request.respond(at: 1)
    }
}
