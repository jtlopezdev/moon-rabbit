// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    import AppKit
    import SwiftTerm
    import Testing

    @testable import MoonRabbit

    extension TerminalWindowTests {
        private var sizeProbe: ShellLaunchPlan {
            shellFixture(
                #"""
                /bin/stty -echo
                printf '\033]0;Geometry\007size:'; /bin/stty size
                IFS= read -r line || exit 2
                /bin/stty -icanon min 0 time 20
                printf '\033[18t'
                size="$(/bin/stty size)"
                expected=$(printf '\033[8;%s;%st' $size)
                n=$(printf %s "$expected" | /usr/bin/wc -c)
                actual=$(/bin/dd bs=1 count="$((n))" 2>/dev/null)
                [ "$actual" = "$expected" ] || exit 3
                printf 'after:%s' "$size"
                """#)
        }

        private var attentionProbe: ShellLaunchPlan {
            shellFixture(
                #"""
                printf '\033]9;notice\007\007\033]7501;state=blocked\007'
                printf '\033]7501;state=blocked\007waiting'
                IFS= read -r line
                """#)
        }

        @Test
        func prismResizeChangesTheActualChildAndItsNextReply() async throws {
            let app = AppFixture(
                sizeProbe,
                makeSession: { PrismSession(frame: $0) })
            defer { app.close() }
            let controller = try #require(app.delegate.controllers.first)
            let window = try #require(controller.window)
            let view = try #require(controller.terminalView as? PrismTerminalView)
            try await waitFor("the PTY geometry") {
                window.title == "Geometry" && view.string.contains("size:")
            }
            let initial = "\(view.rows) \(view.columns)"
            try await waitFor("the first child report") { view.string.contains("size:" + initial) }
            window.setContentSize(NSSize(width: 904, height: 511))
            view.layoutSubtreeIfNeeded()
            let final = "\(view.rows) \(view.columns)"
            #expect(final != initial)
            try app.type("\r", keyCode: 36, in: view)
            try await waitFor("matching ioctl and reply") { view.string.contains("after:" + final) }
        }

        @Test
        func prismShellFeedbackAndCleanup() async throws {
            let session = PrismSession(frame: TerminalWindow.defaultContentRect)
            defer { session.close() }
            var notices = [String]()
            var bells = 0
            var attention = 0
            session.onNotification = { notices.append($0.body) }
            session.onEvent = { event in
                if case .bell = event { bells += 1 }
                if case .programStatusesChanged = event { attention += 1 }
            }
            session.launch(
                attentionProbe)
            session.launch(shellFixture("exit 1"))
            try await waitFor("attention") {
                !notices.isEmpty && session.terminal.string.contains("waiting")
            }
            #expect(notices == ["notice"] && bells == 1 && attention == 1)
            #expect(session.attentionEpisodes[.needsInput] != nil)
            #expect(session.directorySample().current == "/private/tmp")
            #expect(session.foregroundActivity() == .shell)
            #expect(session.closeActivity().foreground == .shell)
            try await closePrism(session)
        }

        private func closePrism(_ session: PrismSession) async throws {
            let complete = try #require(session.close())
            #expect(session.close() == nil)
            #expect(session.isClosed && !session.isRunning && !session.canLaunch)
            #expect(session.attentionEpisodes.isEmpty)
            let last = session.terminal.string
            session.send([120])
            session.dataReceived(slice: [66])
            try await waitFor("prism child reaped") { complete() }
            await drainTerminalCallbacks()
            #expect(session.terminal.string == last)
            #expect(session.prepareFileInsertion() == nil)
        }

        @Test
        func prismFailedLaunchEndsOnce() async throws {
            let probe = ShellProbe(makeSession: { PrismSession(frame: $0) })
            defer { probe.session.close() }
            let missing = "/private/tmp/missing-" + UUID().uuidString
            probe.session.launch(shellFixture("echo impossible").startingIn(missing))
            try await probe.waitForEnd()
            #expect(probe.endings == [.launchFailed])
            #expect(!probe.session.canLaunch)
            #expect(!probe.session.isRunning)
        }

        @Test
        func prismScrollbackAndSelectionSurviveAnExitedChild() async throws {
            let probe = ShellProbe(makeSession: { PrismSession(frame: $0) })
            let session = try #require(probe.session as? PrismSession)
            let view = session.terminal
            let script = #"""
                printf 'first\r\n'
                i=0
                while [ "$i" -lt 100 ]; do printf 'line%s\n' "$i"; i=$((i+1)); done
                printf '\033[38;2;32;80;80;48;5;10;1mFINAL\033[8msecret\033[m'
                """#
            session.launch(shellFixture(script))
            try await probe.waitForEnd()
            #expect(session.hasScrollableHistory && !session.isScrolledBack)
            #expect(view.string.contains("FINAL") && !view.string.contains("secret"))
            view.onScroll?(Int.max)
            #expect(session.isScrolledBack && view.string.hasPrefix("first"))
            try checkPrismReading(session)
            session.performHistoryAction(.returnToLive)
            #expect(view.string.contains("FINAL"))
            session.clearScrollback()
            let file = String(decoding: session.scrollbackExportData(), as: UTF8.self)
            #expect(!file.contains("secret") && !file.contains("first") && file.contains("FINAL"))
            session.close()
            #expect(session.captureReading(.viewport, byteLimit: 100) == .unavailable)
        }

        private func checkPrismReading(_ session: PrismSession) throws {
            let view = session.terminal
            #expect(session.captureReading(.selection, byteLimit: 64) == .unavailable)
            view.setSelectedRange(NSRange(location: 0, length: 5))
            #expect(session.selectionIsActive)
            #expect(session.captureReading(.selection, byteLimit: 5) == .retained("first"))
            #expect(session.captureReading(.selection, byteLimit: 4) == .exceedsLimit)
            view.selectedRanges = [
                NSValue(range: NSRange(location: 0, length: 1)),
                NSValue(range: NSRange(location: 2, length: 1)),
            ]
            #expect(session.captureReading(.selection, byteLimit: 3) == .retained("f\nr"))
            #expect(session.captureReading(.selection, byteLimit: 2) == .exceedsLimit)
            session.optionAsMetaKey = true
            #expect(session.optionAsMetaKey)
            session.applyFont(TerminalFontPreference.systemFont)
            session.zoomText(.increase)
            let size = try #require(view.font?.pointSize)
            session.zoomText(.decrease)
            #expect(view.font?.pointSize == size - 1)
        }
    }
#endif
