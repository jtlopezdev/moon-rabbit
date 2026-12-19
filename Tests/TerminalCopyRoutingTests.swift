// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    import AppKit
    import Carbon.HIToolbox
    import SwiftTerm
    import Testing

    @testable import MoonRabbit

    extension TerminalWindowTests {
        @Test
        func copyFollowsPaneFocusAfterMenuValidation() async throws {
            let fixture = CopyRoutingFixture()
            defer { fixture.close() }
            let controller = try #require(fixture.app.delegate.controllers.first)
            let left = controller.terminal
            let right = try fixture.app.splitRight(in: controller)
            let leftText = try await fixture.selectOutput(in: left, board: fixture.left)
            let rightText = try await fixture.selectOutput(in: right, board: fixture.right)
            try #require(leftText != rightText)
            let command = try await CopyMenu(fixture.app, in: controller)
            let before = (left: fixture.left.changeCount, right: fixture.right.changeCount)
            try command.switchFocusAfterValidation(from: right, to: left)
            fixture.expectUntouched(fixture.left, since: before.left)
            fixture.expectActivity(accepted: 0)
            command.chooseCopy()
            try command.checkFocus(left)
            fixture.expectCopy(leftText, on: fixture.left, since: before.left, accepted: 1)
            fixture.expectUntouched(fixture.right, since: before.right)
            let leftAfter = fixture.left.changeCount
            try command.switchFocusAfterValidation(from: left, to: right)
            fixture.expectUntouched(fixture.right, since: before.right)
            try fixture.app.press("c", keyCode: UInt16(kVK_ANSI_C), in: command.window)
            try command.checkFocus(right)
            fixture.expectCopy(rightText, on: fixture.right, since: before.right, accepted: 2)
            #expect(fixture.left.changeCount == leftAfter)
            try await fixture.checkInput(in: [left, right])
        }

        @Test
        func copyRemainsAvailableAfterShellExit() async throws {
            let fixture = CopyRoutingFixture(shellFixture("printf 'finished'; exit 0"))
            defer { fixture.close() }
            let controller = try #require(fixture.app.delegate.controllers.first)
            let terminal = controller.terminal
            let command = try await CopyMenu(fixture.app, in: controller)
            try await waitFor("the Copy fixture to exit") {
                !terminal.process.running && command.window.title == "Moon Rabbit — Shell exited"
            }
            try fixture.select("finished", in: terminal, board: fixture.left)
            let before = fixture.left.changeCount
            try command.validate(for: terminal)
            try fixture.app.press("c", keyCode: UInt16(kVK_ANSI_C), in: command.window)
            try command.checkFocus(terminal)
            fixture.expectCopy("finished", on: fixture.left, since: before, accepted: 1)
            #expect(command.window.title == "Moon Rabbit — Shell exited")
        }

        @Test
        func findEditorOwnsCopyWhileSearching() async throws {
            let fixture = CopyRoutingFixture()
            defer { fixture.close() }
            let controller = try #require(fixture.app.delegate.controllers.first)
            let terminal = controller.terminal
            _ = try await fixture.selectOutput(in: terminal, board: fixture.left)
            let command = try await CopyMenu(fixture.app, in: controller)
            let before = fixture.left.changeCount
            try command.validate(for: terminal)
            let field = try enterFindQuery("pane", in: terminal, app: fixture.app)
            let editor = try #require(field.currentEditor() as? NSTextView)
            editor.selectAll(nil)
            try #require(editor.selectedRange().length == 4)
            // Inspect AppKit’s target only. Sending Copy here would use the user’s clipboard.
            try command.validate(for: editor)
            fixture.expectUntouched(fixture.left, since: before)
            fixture.expectActivity(accepted: 0)
            try await fixture.checkInput(in: [terminal])
        }
    }
#endif
