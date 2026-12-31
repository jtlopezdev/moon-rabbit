@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func secureKeyboardEntryIsOffByDefaultInTheNativeApplicationMenu() throws {
        let fixture = try SecureKeyboardFixture()
        defer { fixture.app.close() }
        fixture.updateMenu()
        #expect(fixture.item.isEnabled && fixture.item.state == .off)
        #expect(fixture.calls.isEmpty)
    }

    @Test(arguments: [false, true])
    func secureKeyboardSuspendsAndRechecksFocus(background: Bool) throws {
        let fixture = try HostedSecureKeyboard()
        defer { fixture.app.close() }
        try fixture.toggle()
        #expect(fixture.calls == [.enable] && fixture.item.state == .on)
        if background {
            fixture.setActive(false)
            fixture.setActive(false)
            #expect(fixture.calls == [.enable, .disable])
        } else {
            try fixture.app.openFind()
        }
        var editor: NSTextView?
        if !background { editor = try #require(fixture.window.firstResponder as? NSTextView) }
        try fixture.updateMenu()
        #expect(fixture.calls == [.enable, .disable] && fixture.item.state == .mixed)
        if let editor {
            try resumeFromFind(editor, in: fixture)
        } else {
            #expect(fixture.item.isEnabled)
            try fixture.toggle()
            #expect(fixture.item.state == .off)
            fixture.setActive(true)
            #expect(fixture.calls == [.enable, .disable])
        }
    }

    private func resumeFromFind(_ editor: NSTextView, in fixture: HostedSecureKeyboard) throws {
        try fixture.app.key(.escape, in: editor)
        #expect(fixture.window.firstResponder === fixture.terminal)
        try fixture.updateMenu()
        #expect(fixture.calls == [.enable, .disable, .enable] && fixture.item.state == .on)
        try fixture.toggle()
        #expect(
            fixture.calls == [.enable, .disable, .enable, .disable] && fixture.item.state == .off)
    }

    @Test
    func unrelatedNativeSheetSuspendsSecureKeyboardEntryUntilItCloses() async throws {
        let fixture = try SecureKeyboardFixture()
        defer { fixture.app.close() }
        fixture.toggle()
        let alert = NSAlert()
        alert.messageText = "Secure keyboard focus test"
        alert.beginSheetModal(for: fixture.window, completionHandler: nil)
        let sheet = try #require(fixture.window.attachedSheet)
        defer { if fixture.window.attachedSheet === sheet { fixture.window.endSheet(sheet) } }

        #expect(fixture.window.firstResponder === fixture.terminal)
        fixture.updateMenu()
        #expect(fixture.calls == [.enable, .disable] && fixture.item.state == .mixed)
        fixture.window.endSheet(sheet)
        try await eventually(fixture.calls, equals: [.enable, .disable, .enable])
        fixture.updateMenu()
        #expect(fixture.item.state == .on)
    }

    @Test(arguments: [ReleaseRetry.succeeds, .fails, .focusReturns])
    func failedBackgroundReleaseRetriesOnceWhileUnfocused(_ retry: ReleaseRetry) async throws {
        try #require(NSApplication.shared.modalWindow == nil)
        let fixture = try HostedSecureKeyboard()
        defer { fixture.app.close() }
        try #require(fixture.app.delegate.hasTerminalKeyboardFocus(excluding: nil))
        try fixture.toggle()
        try #require(fixture.calls == [.enable])
        fixture.result = -50
        fixture.setActive(false)
        #expect(fixture.calls == [.enable, .disable])
        if retry != .fails { fixture.result = 0 }
        if retry == .focusReturns { fixture.setActive(true) }
        await drainTerminalCallbacks()
        if retry == .focusReturns {
            try fixture.updateMenu()
            #expect(fixture.calls == [.enable, .disable] && fixture.item.state == .on)
        } else {
            #expect(fixture.calls == [.enable, .disable, .disable])
        }
        fixture.result = 0
    }

    @Test
    func secureKeyboardEntryRetriesFailuresWithoutRecordingAnUnheldAcquisition() async throws {
        let fixture = try HostedSecureKeyboard()
        defer { fixture.app.close() }
        fixture.result = -50
        try fixture.toggle()
        #expect(fixture.calls == [.enable] && fixture.item.state == .mixed)
        fixture.result = 0
        fixture.setActive(true)
        #expect(fixture.calls == [.enable, .enable])
        fixture.result = -50
        try fixture.toggle()
        #expect(fixture.calls == [.enable, .enable, .disable] && fixture.item.state == .mixed)
        fixture.result = 0
        try fixture.toggle()
        await drainTerminalCallbacks()
        #expect(
            fixture.calls == [.enable, .enable, .disable, .disable] && fixture.item.state == .off)
    }

    @Test
    func closingTheFocusedTerminalReleasesSecureKeyboardEntry() throws {
        let fixture = try SecureKeyboardFixture()
        defer { fixture.app.close() }
        fixture.toggle()
        fixture.window.close()
        #expect(fixture.calls == [.enable, .disable])
        fixture.updateMenu()
        #expect(fixture.item.state == .mixed)
    }

    @Test
    func selectingANativeTabReevaluatesSecureKeyboardEntryAgainstTheActualKeyWindow() async throws {
        let fixture = try SecureKeyboardFixture()
        defer { fixture.app.close() }
        let other = try #require(fixture.app.open(.newTab, in: fixture.window).window)
        try await fixture.app.selectOtherNativeTab(fixture.window)
        fixture.toggle()
        #expect(fixture.calls == [.enable])

        // The native group can change selection ahead of the key-window handoff.
        try await fixture.app.selectOtherNativeTab(other)
        #expect(fixture.calls == [.enable, .disable])
        try await fixture.app.selectOtherNativeTab(fixture.window)
        #expect(fixture.calls == [.enable, .disable, .enable])
    }

    @Test
    func cancelingQuitResumesSecureKeyboardEntryAndCommittedQuitReleasesIt() async throws {
        let fixture = try SecureKeyboardFixture()
        defer { fixture.app.close() }
        let controller = try #require(fixture.app.delegate.controllers.first)
        try await controller.terminal.sendLine("blocked", until: controller.needsInput)
        fixture.toggle()
        var reply: Bool?
        try #require(fixture.app.delegate.requestTermination { reply = $0 } == .terminateLater)
        #expect(fixture.calls == [.enable, .disable])
        let sheet = try #require(fixture.window.attachedSheet)
        let content = try #require(sheet.contentView)
        try #require(alertButton("Cancel", in: content)).performClick(nil)
        try await eventually(reply == false && fixture.calls == [.enable, .disable, .enable])
        controller.terminal.send(txt: "done-and-prompt\n")
        try await waitFor("the shell to allow quit") { !controller.requiresCloseConfirmation }
        try quitWorkspace(fixture.app)
        #expect(fixture.calls == [.enable, .disable, .enable, .disable])
        fixture.updateMenu()
        #expect(fixture.item.state == .off)
    }
}

enum ReleaseRetry {
    case succeeds, fails, focusReturns
}
