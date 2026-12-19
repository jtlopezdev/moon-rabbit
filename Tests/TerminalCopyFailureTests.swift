// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    import AppKit
    import SwiftTerm
    import Testing

    @testable import MoonRabbit

    extension TerminalWindowTests {
        @Test
        func copyTotalsRespectPauseAcrossNestedPasteboardCalls() async throws {
            let fixture = CopyRoutingFixture()
            defer { fixture.close() }
            let controller = try #require(fixture.app.delegate.controllers.first)
            let view = try #require(controller.terminalView as? SystemAppearanceTerminalView)
            _ = try await fixture.selectOutput(in: view, board: fixture.left)
            let activity = fixture.activity
            for startPaused in [true, false] {
                activity.isPaused = startPaused
                view.copySelection(recording: activity) { _ in
                    activity.isPaused = true
                    activity.isPaused = false
                    return true
                }
                #expect(activity.runtime.events.isEmpty)
                #expect(activity.count(.writeAccepted) == 0)
            }
            view.copySelection(recording: activity) { _ in
                activity.runtime.clear()
                return true
            }
            #expect(activity.runtime.events.isEmpty)
            #expect(activity.count(.writeAccepted) == 1)
        }

        @Test
        func copyReportsSelectionLossBetweenValidationAndDispatch() async throws {
            let fixture = CopyRoutingFixture()
            defer { fixture.close() }
            let controller = try #require(fixture.app.delegate.controllers.first)
            let terminal = controller.terminal
            _ = try await fixture.selectOutput(in: terminal, board: fixture.left)
            let menu = try await CopyMenu(fixture.app, in: controller)
            let before = fixture.left.changeCount
            try menu.validate(for: terminal)
            terminal.selectNone()
            menu.chooseCopy()
            fixture.expectUntouched(fixture.left, since: before)
            try await checkCopyWarning(
                menu, app: fixture.app, title: "Nothing Copied",
                detail: "The selection has no text to copy. The clipboard is unchanged.")
            #expect(fixture.activity.count(.noSelection) == 1)
            fixture.expectUntouched(fixture.left, since: before)
            let outcomes = TerminalCopyActivity.Outcome.allCases
            let counts = outcomes.map(fixture.activity.count)
            try menu.pressDisabledCopy(in: fixture.app)
            #expect(outcomes.map(fixture.activity.count) == counts)
            fixture.expectUntouched(fixture.left, since: before)
            try await fixture.checkInput(in: [terminal])
        }

        @Test
        func rejectedCopyReportsFailureWithoutRetryOrRollback() async throws {
            let fixture = CopyRoutingFixture()
            defer { fixture.close() }
            let controller = try #require(fixture.app.delegate.controllers.first)
            let terminal = try #require(controller.terminalView as? SystemAppearanceTerminalView)
            let board = fixture.left
            let selection = try await fixture.selectOutput(in: terminal, board: board)
            let menu = try await CopyMenu(fixture.app, in: controller)
            try menu.validate(for: terminal)
            var attempts = [String]()
            terminal.copySelection(recording: fixture.activity) { text in
                attempts.append(text)
                board.clearContents()
                #expect(board.setString("another writer", forType: .string))
                return false
            }
            let after = board.changeCount
            try await checkCopyWarning(
                menu, app: fixture.app, title: "Copy Failed",
                detail: "The clipboard may be empty. Try copying again.")
            #expect(attempts == [selection])
            #expect(
                board.changeCount == after && board.string(forType: .string) == "another writer")
            #expect(fixture.activity.count(.writeFailed) == 1)
            #expect(fixture.activity.count(.writeAccepted) == 0)
            try await fixture.checkInput(in: [terminal])
        }

        private func checkCopyWarning(
            _ menu: CopyMenu, app: AppFixture, title: String, detail: String
        ) async throws {
            try await waitFor("Copy warning") { menu.window.attachedSheet?.isVisible == true }
            let sheet = try #require(menu.window.attachedSheet)
            let content = try #require(sheet.contentView)
            for line in [title, detail] {
                #expect(staticTextValues(in: sheet).contains(line))
                #expect(textValues(in: content).contains(line))
            }
            let button = try accessibleAlertButton("OK", in: content)
            #expect(sheet.defaultButtonCell?.controlView === button)
            try app.sendEscape(to: sheet)
            try await waitFor("Copy warning dismissal") {
                menu.window.attachedSheet == nil && menu.window.isKeyWindow
            }
            try menu.checkFocus(menu.controller.terminal)
        }
    }
#endif
