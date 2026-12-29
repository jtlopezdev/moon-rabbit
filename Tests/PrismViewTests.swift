// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import MoonPrism
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func livePrismViewIsReadableAndAcceptsRealKeystrokes() throws {
        let view = PrismTerminalView(frame: CGRect(x: 0, y: 0, width: 320, height: 220))
        let window = NSWindow(
            contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = view
        try #require(window.makeFirstResponder(view))
        try #require(window.firstResponder === view)
        #expect(view.accessibilityLabel() == "Terminal")
        #expect(view.isSelectable && !view.isEditable)
        let engine = LiveSession(size: try #require(LiveSize(columns: 80, rows: 24)))
        var input = [[UInt8]]()
        view.onInput = { input.append(engine.encode($0)) }
        for (key, code) in [
            ("a", kVK_ANSI_A), ("a", kVK_ANSI_A), ("\r", kVK_Return), ("\u{7f}", kVK_Delete),
        ] {
            let event = try prismKey(key, code: code, window: window)
            window.sendEvent(event)
        }
        #expect(input == [[97], [97], [13], [127]])
        #expect(view.string.isEmpty)
    }

    @Test
    func livePrismClipboardCarriesOnlyVisibleText() throws {
        let view = PrismTerminalView(frame: CGRect(x: 0, y: 0, width: 420, height: 200))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        view.clipboard = board
        let blank = PrismViewCell(text: "")
        let pair = [PrismViewCell(text: "界", width: 2), PrismViewCell(text: "", width: 0)]
        let line = [blank] + pair + [PrismViewCell(text: " "), blank]
        view.show([line, [PrismViewCell(text: "X")]], cursor: nil)
        #expect(view.string == " 界 \nX")
        view.selectAll(nil)
        view.copy(nil)
        #expect(board.string(forType: .string) == view.string)
        var pasted: [String] = []
        view.onPaste = { pasted.append($0) }
        view.paste(nil)
        #expect(pasted == [" 界 \nX"])
        view.show([[blank]], cursor: nil)
        #expect(view.selectedRange().length == 0)
    }

    @Test
    func livePrismCursorKeysAndModifiedInputFollowTerminalMode() throws {
        let view = PrismTerminalView(frame: .zero)
        var engine = LiveSession(size: try #require(LiveSize(columns: 80, rows: 24)))
        try #require(engine.start() == true)
        var input = [[UInt8]]()
        view.onInput = { input.append(engine.encode($0)) }
        view.keyDown(with: try prismKey("\u{f700}", code: kVK_UpArrow))
        _ = engine.receive([27, 91, 63, 49, 104])
        view.keyDown(with: try prismKey("\u{f700}", code: kVK_UpArrow))
        view.keyDown(
            with: try prismKey("\u{f700}", code: kVK_UpArrow, flags: [.control, .shift]))
        view.keyDown(with: try prismKey("\u{f704}", code: kVK_F1))
        view.keyDown(with: try prismKey("\u{f70f}", code: kVK_F12, flags: .option))
        view.keyDown(with: try prismKey("\u{f728}", code: kVK_ForwardDelete))
        view.keyDown(with: try prismKey("\t", code: kVK_Tab))
        view.keyDown(with: try prismKey("\t", code: kVK_Tab, flags: .shift))
        view.optionAsMetaKey = false
        view.keyDown(with: try prismKey("é", code: kVK_ANSI_E, flags: .option))
        view.optionAsMetaKey = true
        view.keyDown(with: try prismKey("d", code: kVK_ANSI_D, flags: .option))
        let expected = [
            "\u{1b}[A", "\u{1b}OA", "\u{1b}[1;6A", "\u{1b}OP", "\u{1b}[24;3~", "\u{1b}[3~",
            "\t", "\u{1b}[Z", "é", "\u{1b}d",
        ]
        #expect(input == expected.map { Array($0.utf8) })
    }

    @Test
    func livePrismControlKeysPreserveTheControlByte() throws {
        let view = PrismTerminalView(frame: .zero)
        let engine = LiveSession(size: try #require(LiveSize(columns: 80, rows: 24)))
        var input = [[UInt8]]()
        view.onInput = { input.append(engine.encode($0)) }
        for (key, code) in [
            ("c", kVK_ANSI_C), (" ", kVK_Space), ("?", kVK_ANSI_Slash), ("\u{3}", kVK_ANSI_C),
        ] {
            view.keyDown(with: try prismKey(key, code: code, flags: .control))
        }
        view.keyDown(with: try prismKey("", code: kVK_ANSI_A))
        #expect(input == [[3], [0], [127], [3]])
    }

    @Test
    func livePrismWheelAndShiftPagesMoveHistoryWithoutTyping() throws {
        let view = PrismTerminalView(frame: CGRect(x: 0, y: 0, width: 320, height: 140))
        var lines = [Int]()
        var bytes = [LiveInput]()
        var samples = [LiveWheelSample]()
        view.onInput = { bytes.append($0) }
        view.onScroll = { lines.append($0) }
        view.onWheel = { samples.append($0) }
        let wheel = try #require(
            CGEvent(
                scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 3, wheel2: 0,
                wheel3: 0))
        wheel.flags = []
        view.scrollWheel(with: try #require(NSEvent(cgEvent: wheel)))
        view.keyDown(with: try prismKey("\u{f72c}", code: kVK_PageUp, flags: .shift))
        view.keyDown(with: try prismKey("\u{f72d}", code: kVK_PageDown, flags: .shift))
        let sample = try #require(samples.first)
        #expect(samples.count == 1 && sample.delta == 3 * sample.unitsPerLine)
        #expect(sample.phase == .unphased && sample.target == .cell(column: 0, row: 0))
        #expect(lines == [view.rows, -view.rows])
        #expect(bytes.isEmpty)
    }

    @Test
    func livePrismMeasuredGridReportsOnlyChangedSizes() {
        let view = PrismTerminalView(frame: .zero)
        #expect(view.columns == 2 && view.rows == 1)
        var sizes = [[Int]]()
        view.onResize = { sizes.append([$0, $1]) }
        let viewport = view.minimumViewportSize
        view.setFrameSize(viewport)
        #expect(sizes.isEmpty)
        let size = CGSize(width: viewport.width * 5, height: viewport.height * 3)
        view.setFrameSize(size)
        view.setFrameSize(size)
        #expect(sizes == [[10, 3]])
        view.applyFont(TerminalFontPreference.systemFont.withSize(26))
        #expect(sizes.count == 2)
        #expect(view.columns < 10 && view.rows < 3)
        view.setFrameSize(CGSize(width: 30000, height: 30000))
        #expect(sizes.last == [1_000, 500])
    }

    @Test
    func livePrismPasteMenuEnablesOnlyForTextAndAnInputTarget() throws {
        let view = PrismTerminalView(frame: .zero)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        view.clipboard = board
        let paste = NSMenuItem(
            title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        #expect(!view.validateUserInterfaceItem(paste))
        view.onPaste = { _ in }
        #expect(!view.validateUserInterfaceItem(paste))
        board.setString("example", forType: .string)
        #expect(view.validateUserInterfaceItem(paste))
        #expect(view.validateMenuItem(paste))
        let copy = NSMenuItem(
            title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        #expect(!view.validateUserInterfaceItem(copy))
        view.copy(nil)
        #expect(board.string(forType: .string) == "example")
    }

    @Test
    func prismEncodesCursorKeysAtAdmission() async throws {
        let probe = ShellProbe(makeSession: startupSession)
        let session = try #require(probe.session as? PrismSession)
        defer { session.close() }
        session.launch(cursorKeyProbe)
        let view = session.terminal
        try await waitFor("cursor fixture") { view.string.contains("ready") }
        let admit = try #require(view.onInput)
        let arrow = try prismKey("\u{f700}", code: kVK_UpArrow)
        let modes = ["h", "h", "l"]
        let prediction = session.machine.replay(
            modes.flatMap { mode -> [LiveObservation] in
                [.output(Array("\u{1b}[?1\(mode)".utf8)), .input(.key(.up), admitted: true)]
            })
        let app = LiveEffect.input([27, 79, 65])
        #expect(prediction.effects == [[], [app], [], [app], [], [.input([27, 91, 65])]])
        for mode in modes {
            // The PTY changes DECCKM after AppKit identifies the key but before admission.
            view.onInput = { [weak session] key in
                session?.dataReceived(slice: Array("\u{1b}[?1\(mode)".utf8)[...])
                admit(key)
            }
            view.keyDown(with: arrow)
        }
        try await probe.waitForEnd()
        #expect(probe.endings == [.exited(7)])
    }

    private var cursorKeyProbe: ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty raw -echo min 0 time 20 || exit 1
            printf ready
            actual=$(/bin/dd bs=1 count=9 2>/dev/null)
            [ "$actual" = "$(printf '\033OA\033OA\033[A')" ] || exit 2
            exit 7
            """#)
    }

    func prismKey(
        _ key: String, code: Int, flags: NSEvent.ModifierFlags = [], window: NSWindow? = nil
    ) throws -> NSEvent {
        try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                windowNumber: window?.windowNumber ?? 0, context: nil, characters: key,
                charactersIgnoringModifiers: key, isARepeat: false, keyCode: UInt16(code)))
    }
}
