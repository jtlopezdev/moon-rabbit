// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import MoonPrism

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func prismWheelReachesTheAlternatePage() async throws {
        let (probe, session) = try ShellProbe.prism()
        let view = try await session.launch(wheelReader, until: "latest", for: "alternate screen")
        try view.turnWheel(2)
        try view.turnWheel(-1)
        try await probe.expectEnd(.exited(0))
        #expect(view.string.contains("earlier"))
    }

    @Test
    func prismWheelKeepsLocalHistoryWhenReportingIsOff() async throws {
        let session = PrismSession.child()
        session.runShell(
            #"""
            printf '\033[?1000;1006h\033[?1000l'
            i=0
            while [ "$i" -lt 100 ]; do printf 'line%s\n' "$i"; i=$((i+1)); done
            printf 'latest'
            read -r line
            """#)
        let view = session.terminal
        try await view.waitForText("latest", for: "main screen history")
        try view.turnWheel(3)
        #expect(session.machine.scrolledBack == 3)
        #expect(!view.string.contains("latest"))
        try view.turnWheel(-3)
        #expect(view.string.contains("latest"))
    }

    @Test
    func prismResizeKeepsTheTextUnderTheReaderWhileTheChildRuns() async throws {
        let session = PrismSession.child()
        let view = session.terminal
        let minimum = view.minimumViewportSize
        let full = CGSize(width: minimum.width * 2, height: minimum.height * 2)
        view.setFrameSize(full)
        session.runShell(#"printf 'ABCD\r\nEFGH\r\nIJKL\r\nMNOP'; read -r line"#)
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

    @Test
    func prismReplaysWheelRoutingBeforeTheNextFrame() async throws {
        let (session, view, home) = try await rawReader("the wheel reader's final line feed")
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
        let view = try await hostedPrism(
            "printf '(https://example.org/page?q=1#here).'; read -r line", until: "here",
            for: "web address")
        var opened = [URL]()
        view.smokeSession.links.open = { opened.append($0) }
        let layout = try #require(view.layoutManager)
        let container = try #require(view.textContainer)
        let last = (view.string as NSString).range(of: "e)")
        try #require(last.location != NSNotFound)
        let glyph = layout.glyphIndexForCharacter(at: last.location)
        let rect = layout.boundingRect(
            forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        try view.commandClick(x: rect.maxX - 1)
        #expect(opened.map(\.absoluteString) == ["https://example.org/page?q=1#here"])
    }

    @Test(arguments: [
        ("page", false, "link label", "open confirmed"),
        ("old", true, "initial link", "sheet dismissal"),
    ])
    func prismConfirmsOnlyTheDisplayedLink(
        _ path: String, repaint: Bool, initial: String, dismissed: String
    ) async throws {
        let destination = "https://example.org/" + path
        let view = try await hostedPrism(
            #"printf '\033]8;;\#(destination)\007Web label\033]8;;\007'; read -r line"#,
            until: "Web label", for: initial)
        let window = try #require(view.window)
        let session = view.smokeSession
        var opened = [URL]()
        session.links.open = { url in
            if repaint { Issue.record("Opened a replaced destination") } else { opened.append(url) }
        }
        try view.commandClick()
        if !repaint { #expect(opened.isEmpty) }
        let content = try #require(window.attachedSheet?.contentView)
        if repaint {
            session.receive("\r\u{1b}]8;;https://example.org/new\u{7}Web label\u{1b}]8;;\u{7}")
            let url = try #require(URL(string: "https://example.org/new"))
            try await eventually(session.links.link(at: 2) == .labeled(url))
        }
        try accessibleAlertButton("Open Link", in: content).performClick(nil)
        try await waitFor(dismissed) { window.attachedSheet == nil }
        await drainTerminalCallbacks()
        if !repaint { #expect(opened.map(\.absoluteString) == [destination]) }
    }

    @Test
    func prismCommandDragCannotLaunchTheBrowser() async throws {
        let view = try await hostedPrism(
            "printf https://example.org; read -r line", until: "example.org", for: "web address")
        let window = try #require(view.window)
        var opened = [URL]()
        view.smokeSession.links.open = { opened.append($0) }
        let link = view.convert(NSPoint(x: 25, y: 8), to: nil)
        let blank = view.convert(NSPoint(x: 25, y: 80), to: nil)
        let down = try window.linkClick(.leftMouseDown, at: link)
        view.mouseDown(with: down)
        #expect(opened.isEmpty)
        view.mouseDragged(with: try window.linkClick(.leftMouseDragged, at: blank))
        view.mouseUp(with: try window.linkClick(.leftMouseUp, at: link))
        #expect(opened.isEmpty)
        view.mouseDown(with: down)
        view.mouseUp(with: try window.linkClick(.leftMouseUp, at: blank))
        #expect(opened.isEmpty)
    }

    @Test
    func prismRejectsFileMetadataAndConcealedLabels() async throws {
        let session = PrismSession.child()
        session.runShell(
            #"""
            printf '\033]8;;file:///tmp/a\007./local\033]8;;\007 '
            printf '\033]8;;https://example.org\007\033[8mhidden\033[0m\033]8;;\007 done'
            read -r line
            """#)
        try await session.terminal.waitForText("done", for: "concealed label")
        #expect(session.links.link(at: 1) == nil)
        #expect(session.links.link(at: 9) == nil)
        #expect(!session.terminal.string.contains("hidden"))
    }
}

private let wheelReader = shellFixture(
    #"""
    /bin/stty raw -echo min 0 time 10 || exit 1
    printf '\033[?1049h\033[?1007l\033[?1000h\033[?1002h\033[?1003h\033[?1006hlatest'
    expected=$(printf '\033[<64;1;1M\033[<64;1;1M\033[<65;1;1M')
    actual=$(/bin/dd bs=1 count="${#expected}" 2>/dev/null)
    [ "$actual" = "$expected" ] && printf '\033[H earlier'
    """#)

extension PrismTerminalView {
    func commandClick(x: CGFloat = 25) throws {
        let window = try #require(self.window)
        let point = convert(NSPoint(x: x, y: 8), to: nil)
        mouseDown(with: try window.linkClick(.leftMouseDown, at: point))
        #expect(window.attachedSheet == nil)
        mouseUp(with: try window.linkClick(.leftMouseUp, at: point))
    }
}
