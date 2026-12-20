// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    import AppKit
    import Testing

    @testable import MoonRabbit

    extension TerminalWindowTests {
        @Test
        func livePrismCopyRecordsTheExitedDocumentAndRejectsClose() async throws {
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let suite = UUID().uuidString
            let defaults = AppFixture.isolatedDefaults(suiteName: suite)
            defer { defaults.removePersistentDomain(forName: suite) }
            let activity = TerminalCopyActivity(defaults: defaults, pasteboard: board)
            let probe = ShellProbe(makeSession: {
                startupSession(
                    $0, copyActivity: activity, trialEnvironment: ["MOON_RABBIT_PRISM_LIVE": "1"])
            })
            defer { probe.session.close() }
            let view = try #require(probe.session.view as? PrismTerminalView)
            try #require(view.clipboard === board)
            probe.session.launch(shellFixture("printf ABC"))
            try await probe.waitForEnd()
            view.setSelectedRange(NSRange(location: 0, length: 3))
            let copy = NSMenuItem(
                title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
            try #require(view.validateUserInterfaceItem(copy))
            #expect(activity.runtime.events.isEmpty)
            view.copy(copy)
            #expect(board.data(forType: .string) == Data("ABC".utf8))
            #expect(activity.count(.writeAccepted) == 1)
            probe.session.close()
            try checkClosedPrismCopy(view, item: copy, activity: activity)
        }

        private func checkClosedPrismCopy(
            _ view: PrismTerminalView, item: NSMenuItem, activity: TerminalCopyActivity
        ) throws {
            let board = activity.pasteboard
            board.clearContents()
            try #require(board.setString("sentinel", forType: .string))
            let before = board.changeCount
            #expect(view.selectedPlainText == "ABC")
            #expect(!view.validateUserInterfaceItem(item))
            view.copy(item)
            #expect(board.changeCount == before && board.string(forType: .string) == "sentinel")
            #expect(activity.count(.writeAccepted) == 1 && activity.count(.noSelection) == 1)
            #expect(activity.runtime.events.map(\.action) == [.copy, .copy])
            #expect(activity.runtime.events.map(\.outcome) == [.writeAccepted, .staleTarget])
            activity.isPaused = true
            view.copy(item)
            #expect(board.changeCount == before && activity.runtime.events.count == 2)
        }

        @Test
        func livePrismCopyRejectsAClosedDocumentWithoutARecorder() {
            let session = PrismSession(frame: TerminalWindow.defaultContentRect)
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let view = session.terminal
            view.clipboard = board
            view.show([[PrismViewCell(text: "X")]], cursor: nil)
            view.selectAll(nil)
            session.close()
            let before = board.changeCount
            view.copy(nil)
            #expect(board.changeCount == before)
        }

        @Test
        func livePrismPasteRechecksFocusAtDispatch() throws {
            let view = PrismTerminalView(frame: TerminalWindow.defaultContentRect)
            let window = NSWindow(
                contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.contentView = view
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            view.clipboard = board
            var values = [String]()
            view.onPaste = { values.append($0) }
            try #require(board.setString("input", forType: .string))
            let paste = NSMenuItem(
                title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
            try #require(window.makeFirstResponder(view))
            try #require(view.validateMenuItem(paste))
            try #require(window.makeFirstResponder(nil))
            view.paste(paste)
            #expect(values.isEmpty)
            #expect(!view.validateUserInterfaceItem(paste))
            try #require(window.makeFirstResponder(view))
            view.paste(paste)
            #expect(values == ["input"])
        }
    }
#endif
