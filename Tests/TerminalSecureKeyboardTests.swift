import AppKit
import Carbon.HIToolbox
import Testing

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

    @Test
    func secureKeyboardEntryReleasesForFindAndResumesWhenEscapeFocusesTheTerminal() throws {
        let fixture = try SecureKeyboardFixture()
        defer { fixture.app.close() }
        fixture.toggle()
        #expect(fixture.calls == [.enable] && fixture.item.state == .on)

        try fixture.app.press("f", keyCode: UInt16(kVK_ANSI_F), in: fixture.window)
        let editor = try #require(fixture.window.firstResponder as? NSTextView)
        fixture.updateMenu()
        #expect(fixture.calls == [.enable, .disable] && fixture.item.state == .mixed)

        try fixture.app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: editor)
        #expect(fixture.window.firstResponder === fixture.terminal)
        fixture.updateMenu()
        #expect(fixture.calls == [.enable, .disable, .enable] && fixture.item.state == .on)
        fixture.toggle()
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
        try await waitFor("the closed sheet to return secure input to the terminal") {
            fixture.calls == [.enable, .disable, .enable]
        }
        fixture.updateMenu()
        #expect(fixture.item.state == .on)
    }

    @Test
    func secureKeyboardEntryCanBeRevokedWhileTheAppIsInTheBackground() throws {
        let fixture = try SecureKeyboardFixture()
        defer { fixture.app.close() }
        fixture.toggle()
        fixture.setActive(false)
        fixture.setActive(false)
        #expect(fixture.calls == [.enable, .disable])
        fixture.updateMenu()
        #expect(fixture.item.isEnabled && fixture.item.state == .mixed)
        fixture.toggle()
        #expect(fixture.item.state == .off)
        fixture.setActive(true)
        #expect(fixture.calls == [.enable, .disable])
    }

    @Test
    func failedBackgroundReleaseRetriesWithoutAnotherFocusEvent() async throws {
        try #require(NSApplication.shared.modalWindow == nil)
        let fixture = try SecureKeyboardFixture()
        defer { fixture.app.close() }
        try #require(fixture.app.delegate.hasTerminalKeyboardFocus(excluding: nil))
        fixture.toggle()
        try #require(fixture.calls == [.enable])
        fixture.result = -50
        fixture.setActive(false)
        #expect(fixture.calls == [.enable, .disable])
        fixture.result = 0
        await drainTerminalCallbacks()
        #expect(fixture.calls == [.enable, .disable, .disable])
    }

    @Test
    func aQueuedReleaseRetryKeepsProtectionIfTerminalFocusReturnsFirst() async throws {
        let fixture = try SecureKeyboardFixture()
        defer { fixture.app.close() }
        fixture.toggle()
        fixture.result = -50
        fixture.setActive(false)
        fixture.result = 0
        fixture.setActive(true)
        await drainTerminalCallbacks()
        fixture.updateMenu()
        #expect(fixture.calls == [.enable, .disable] && fixture.item.state == .on)
    }

    @Test
    func failedBackgroundReleaseMakesOnlyOneDeferredAttempt() async throws {
        let fixture = try SecureKeyboardFixture()
        defer { fixture.app.close() }
        fixture.toggle()
        fixture.result = -50
        fixture.setActive(false)
        await drainTerminalCallbacks()
        #expect(fixture.calls == [.enable, .disable, .disable])
        fixture.result = 0
    }

    @Test
    func secureKeyboardEntryRetriesFailuresWithoutRecordingAnUnheldAcquisition() async throws {
        let fixture = try SecureKeyboardFixture()
        defer { fixture.app.close() }
        fixture.result = -50
        fixture.toggle()
        #expect(fixture.calls == [.enable] && fixture.item.state == .mixed)
        fixture.result = 0
        fixture.setActive(true)
        #expect(fixture.calls == [.enable, .enable])
        fixture.result = -50
        fixture.toggle()
        #expect(fixture.calls == [.enable, .enable, .disable] && fixture.item.state == .mixed)
        fixture.result = 0
        fixture.toggle()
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
        try fixture.app.press("t", keyCode: UInt16(kVK_ANSI_T), in: fixture.window)
        let other = try #require(fixture.app.delegate.controllers.last?.window)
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
        controller.terminal.send(txt: "blocked\n")
        try await waitFor("the shell to request input") { controller.needsInput }
        fixture.toggle()
        var reply: Bool?
        try #require(fixture.app.delegate.requestTermination { reply = $0 } == .terminateLater)
        #expect(fixture.calls == [.enable, .disable])
        let sheet = try #require(fixture.window.attachedSheet)
        let content = try #require(sheet.contentView)
        let cancel = try #require(alertButton("Cancel", in: content))
        cancel.performClick(nil)
        try await waitFor("the canceled quit to restore terminal protection") {
            reply == false && fixture.calls == [.enable, .disable, .enable]
        }
        controller.terminal.send(txt: "done-and-prompt\n")
        try await waitFor("the shell to allow quit") { !controller.requiresCloseConfirmation }
        try quitWorkspace(fixture.app)
        #expect(fixture.calls == [.enable, .disable, .enable, .disable])
        fixture.updateMenu()
        #expect(fixture.item.state == .off)
    }
}
