// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import MoonPrism
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func prismWheelReachesTheAlternatePage() async throws {
        let probe = ShellProbe(makeSession: startupSession)
        let session = try #require(probe.session as? PrismSession)
        defer { session.close() }
        session.launch(wheelReader)
        let view = session.terminal
        try await waitFor("alternate screen") { view.string.contains("latest") }
        try view.turnWheel(2)
        try view.turnWheel(-1)
        try await probe.waitForEnd()
        #expect(probe.endings == [.exited(0)])
        #expect(view.string.contains("earlier"))
    }

    @Test
    func prismWheelKeepsLocalHistoryWhenReportingIsOff() async throws {
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        session.launch(
            shellFixture(
                #"""
                printf '\033[?1000;1006h\033[?1000l'
                i=0
                while [ "$i" -lt 100 ]; do printf 'line%s\n' "$i"; i=$((i+1)); done
                printf 'latest'
                read -r line
                """#))
        let view = session.terminal
        try await waitFor("main screen history") { view.string.contains("latest") }
        try view.turnWheel(3)
        #expect(session.machine.scrolledBack == 3)
        #expect(!view.string.contains("latest"))
        try view.turnWheel(-3)
        #expect(view.string.contains("latest"))
    }

    @Test
    func prismResizeKeepsTheTextUnderTheReaderWhileTheChildRuns() async throws {
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        let view = session.terminal
        let minimum = view.minimumViewportSize
        let full = CGSize(width: minimum.width * 2, height: minimum.height * 2)
        view.setFrameSize(full)
        session.launch(shellFixture(#"printf 'ABCD\r\nEFGH\r\nIJKL\r\nMNOP'; read -r line"#))
        try await waitFor("last two rows") { view.string == "IJKL\nMNOP" }
        try view.turnWheel(2)
        try #require(view.string == "ABCD\nEFGH")
        view.setFrameSize(CGSize(width: minimum.width, height: full.height))
        #expect(view.string == "AB\nCD")
        #expect(session.machine.scrolledBack == 6)
        view.setFrameSize(full)
        #expect(view.string == "ABCD\nEFGH")
        try view.turnWheel(-2)
        #expect(view.string == "IJKL\nMNOP" && session.isRunning)
    }

    private var wheelReader: ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty raw -echo min 0 time 10 || exit 1
            printf '\033[?1049h\033[?1007l\033[?1000h\033[?1002h\033[?1003h\033[?1006hlatest'
            expected=$(printf '\033[<64;1;1M\033[<64;1;1M\033[<65;1;1M')
            actual=$(/bin/dd bs=1 count="${#expected}" 2>/dev/null)
            [ "$actual" = "$expected" ] && printf '\033[H earlier'
            """#)
    }

    @Test
    func prismReplaysWheelRoutingBeforeTheNextFrame() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        session.launch(rawInputReader(in: home))
        let view = session.terminal
        try await waitFor("the wheel reader's final line feed") { session.machine.cursor?.row == 1 }
        let prefix = Array((String(repeating: "\n", count: view.rows) + "Z\u{1b}[?1000;1006").utf8)
        let press = Array("\u{1b}[<64;1;1M".utf8)
        expectWheelReplay(session.machine, prefix: prefix, press: press)
        session.dataReceived(slice: prefix[...])
        try view.turnWheel(1)
        #expect(session.machine.scrolledBack == 1 && !view.string.contains("Z"))
        try view.turnWheel(-1)
        #expect(session.inputRevision == 0 && view.string.contains("Z"))
        // The final h enables reporting before the scheduled draw can present it.
        session.dataReceived(slice: [104])
        #expect(session.machine.wheelReport(lines: 1, column: 0, row: 0) == nil)
        try view.turnWheel(1)
        #expect(session.inputRevision == 1)
        try view.turnWheel(1)
        #expect(session.inputRevision == 2)
        try await session.verifyRecordedInput(
            Data(press + press), writes: 2, at: home.appendingPathComponent("bytes"))
    }

    private func expectWheelReplay(_ start: LiveSession, prefix: [UInt8], press: [UInt8]) {
        let up = LiveObservation.wheel(lines: 1, column: 0, row: 0, admitted: true)
        let down = LiveObservation.wheel(lines: -1, column: 0, row: 0, admitted: true)
        let run = start.replay([.output(prefix), up, down, .output([104]), up, up])
        #expect(run.effects == [[], [], [], [], [.input(press)], [.input(press)]])
    }
}

extension TerminalWindowTests {
    @Test
    func prismCommandClickOpensVisibleWebAddress() async throws {
        let app = AppFixture(
            shellFixture("printf '(https://example.org/page?q=1#here).'; read -r line"),
            makeSession: startupSession)
        defer { app.close() }
        let view = try #require(app.delegate.controllers.first?.prism)
        try await waitFor("web address") { view.string.contains("here") }
        var opened = [URL]()
        view.smokeSession.links.open = { opened.append($0) }
        let layout = try #require(view.layoutManager)
        let container = try #require(view.textContainer)
        let last = (view.string as NSString).range(of: "e)")
        try #require(last.location != NSNotFound)
        let glyph = layout.glyphIndexForCharacter(at: last.location)
        let rect = layout.boundingRect(
            forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        try commandClick(view, x: rect.maxX - 1)
        #expect(opened.map(\.absoluteString) == ["https://example.org/page?q=1#here"])
    }

    @Test
    func prismCommandClickConfirmsLabeledLink() async throws {
        let app = AppFixture(
            shellFixture(
                #"printf '\033]8;;https://example.org/page\007Web label\033]8;;\007'; read -r line"#
            ),
            makeSession: startupSession)
        defer { app.close() }
        let view = try #require(app.delegate.controllers.first?.prism)
        try await waitFor("link label") { view.string.contains("Web label") }
        let window = try #require(view.window)
        var opened = [URL]()
        view.smokeSession.links.open = { opened.append($0) }
        try commandClick(view)
        #expect(opened.isEmpty)
        let content = try #require(window.attachedSheet?.contentView)
        try accessibleAlertButton("Open Link", in: content).performClick(nil)
        try await waitFor("open confirmed") { window.attachedSheet == nil }
        await drainTerminalCallbacks()
        #expect(opened.map(\.absoluteString) == ["https://example.org/page"])
    }

    @Test
    func prismCommandDragCannotLaunchTheBrowser() async throws {
        let app = AppFixture(
            shellFixture("printf https://example.org; read -r line"), makeSession: startupSession)
        defer { app.close() }
        let view = try #require(app.delegate.controllers.first?.prism)
        try await waitFor("web address") { view.string.contains("example.org") }
        let window = try #require(view.window)
        var opened = [URL]()
        view.smokeSession.links.open = { opened.append($0) }
        let link = view.convert(NSPoint(x: 25, y: 8), to: nil)
        let blank = view.convert(NSPoint(x: 25, y: 80), to: nil)
        let down = try linkClick(.leftMouseDown, at: link, in: window)
        view.mouseDown(with: down)
        #expect(opened.isEmpty)
        view.mouseDragged(with: try linkClick(.leftMouseDragged, at: blank, in: window))
        view.mouseUp(with: try linkClick(.leftMouseUp, at: link, in: window))
        #expect(opened.isEmpty)
        view.mouseDown(with: down)
        view.mouseUp(with: try linkClick(.leftMouseUp, at: blank, in: window))
        #expect(opened.isEmpty)
    }

    func commandClick(_ view: PrismTerminalView, x: CGFloat = 25) throws {
        let window = try #require(view.window)
        let point = view.convert(NSPoint(x: x, y: 8), to: nil)
        view.mouseDown(with: try linkClick(.leftMouseDown, at: point, in: window))
        #expect(window.attachedSheet == nil)
        view.mouseUp(with: try linkClick(.leftMouseUp, at: point, in: window))
    }
}

extension TerminalWindowTests {
    @Test
    func prismWebAddressRequiresAnIntactVisibleToken() {
        let url = "http://localhost:8080/docs"
        let display = "🐇 http://local\nhost:8080/docs"
        let joined = [false, true]
        #expect(
            PrismLinks.webAddress(in: display, at: 21, joins: joined, clips: [])?.absoluteString
                == url)
        #expect(PrismLinks.webAddress(in: display, at: 21, joins: [], clips: []) == nil)
        #expect(
            PrismLinks.webAddress(in: display, at: 21, joins: joined, clips: [(false, true)]) == nil
        )
        #expect(PrismLinks.webAddress(in: url, at: 3, joins: [true], clips: []) == nil)
        #expect(PrismLinks.webAddress(in: "(" + url + ")", at: 0, joins: [], clips: []) == nil)
    }

    @Test
    func prismRejectsFileMetadataAndConcealedLabels() async throws {
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        session.launch(
            shellFixture(
                #"""
                printf '\033]8;;file:///tmp/a\007./local\033]8;;\007 '
                printf '\033]8;;https://example.org\007\033[8mhidden\033[0m\033]8;;\007 done'
                read -r line
                """#))
        try await waitFor("concealed label") { session.terminal.string.contains("done") }
        #expect(session.links.link(at: 1) == nil)
        #expect(session.links.link(at: 9) == nil)
        #expect(!session.terminal.string.contains("hidden"))
    }

    @Test
    func prismRechecksLabeledDestinationAfterRepaint() async throws {
        let app = AppFixture(
            shellFixture(
                #"printf '\033]8;;https://example.org/old\007Web label\033]8;;\007'; read -r line"#),
            makeSession: startupSession)
        defer { app.close() }
        let view = try #require(app.delegate.controllers.first?.prism)
        try await waitFor("initial link") { view.string.contains("Web label") }
        let window = try #require(view.window)
        let session = view.smokeSession
        session.links.open = { _ in Issue.record("Opened a replaced destination") }
        try commandClick(view)
        let content = try #require(window.attachedSheet?.contentView)
        let changed = "\r\u{1b}]8;;https://example.org/new\u{7}Web label\u{1b}]8;;\u{7}"
        session.dataReceived(slice: Array(changed.utf8)[...])
        let url = try #require(URL(string: "https://example.org/new"))
        try await waitFor("repaint with unchanged label") {
            session.links.link(at: 2) == .labeled(url)
        }
        try accessibleAlertButton("Open Link", in: content).performClick(nil)
        try await waitFor("sheet dismissal") { window.attachedSheet == nil }
        await drainTerminalCallbacks()
    }
}
