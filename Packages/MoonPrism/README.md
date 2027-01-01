<!--
SPDX-FileCopyrightText: 2026 James Lopez
SPDX-License-Identifier: MPL-2.0
-->

# Moon Prism

Moon Rabbit’s terminal engine is a headless Swift 6 library. A reader can keep an excerpt while a program keeps writing. A follower needs evidence that the original text survived. The two decisions have different inputs and lifetimes.

## Run independently

With Swift 6 on macOS or Linux, run these commands from the directory containing this package's `Package.swift`. You can copy this directory out of the application repository. The package has no external dependencies and needs no window server, shell session under test or Xcode project.

```sh
swift build
swift test
swift test -c release
```

Start with [the interaction test](Tests/MoonPrismTests/InteractionTests.swift) to see a repaint that leaves the cursor and text unchanged but ends following.

## Live sessions

[LiveSession](Sources/MoonPrism/LiveSession.swift) is a value that can drive an interactive pane. The host owns the process, serializes observations, checks whether a recipient is still eligible and performs I/O. A copy can simulate another future, including an incomplete UTF-8 scalar or pending control sequence. Copying it never copies a child or grants permission to deliver an effect.

1. Create a `LiveSize` with 2–1,000 columns and 1–500 rows. Create one session per child and call `start()` once. The main page keeps 2,000 previous physical rows by default. A supplied limit is clamped to 0–20,000. Moon Rabbit requests 20,000.
2. Feed ordered byte slices to `receive`. Handle returned effects in order, including repeated replies. A complete cursor query produces a reply in that call. A query needs neither another read nor a draw. For keyboard input, use `encode` at the point of admission. Commit the proposed bytes with `input` only when admitted. A proposal alone says nothing about delivery.
3. Apply each observed rectangle with `resize`. Normal text reflows on width changes. A height change uses unused space and bounded history. The alternate page has no scrollback and preserves clipped columns across width changes until edited. Both pages resize, including the inactive one.
4. Use `viewport()` for a rectangular grid of styled cells, `viewportContent` for the same rows without trailing padding, `captureViewport(byteLimit:)` for a retained reading and `export()` for the active document including its history. Raw cells include rendition and original spelling. Mask concealed glyphs at display boundaries. The reading and export already mask them. A clipped alternate row can export more than the viewport shows.
5. Call `end` on failed launch or final child status after draining output. A truncated scalar becomes U+FFFD. The document remains readable and resizable. `close()` retires the session, freezing the viewport and history. Relaunch requires a fresh value.

When you scroll into history, the first visible cell anchors the top row. Widening can expose earlier text on that row. Narrowing again follows the original cell. If it is evicted, reading continues from the start of the oldest remaining row. The viewport resumes following output when the anchor reaches the live screen, the host admits nonempty input, history is cleared or the terminal switches pages.

A [document selection](Tests/MoonPrismTests/LiveSelectionTests.swift) can cross the viewport in either direction. Read `session.document` once per presentation. Its `rows` start at the oldest retained row and `viewport` identifies the visible slice. Pass two physical row numbers with UTF-16 insertion offsets to `selection(from:to:)`. Invalid positions and split surrogate pairs are rejected. Read `text(for:)` for the literal selection with concealed cells masked and soft wraps joined. Use `text(in:)` or `content(in:)` for individual physical rows and wrap flags.

Keep the original drag anchor when reversing direction. Between same-size presentations, use `rebased(_:from:)` on the next document before reusing a selection. It accounts for evicted predecessors and rejects a changed grid, a page switch or a selection whose rows no longer share the same layout. The check applies to two snapshots. It does not establish continuous provenance.

For a [resize with a selection](Tests/MoonPrismTests/LiveSelectionReflowTests.swift), supply an array of ranges from the current document to `session.resize(size, preserving: &ranges)`. If output arrived since the last presentation, rebase the ranges through those edits first. The resize updates the grid and ranges together, keeping their order. A rejected resize leaves both unchanged.

Reflow matches hard lines from the end of retained output. It counts stored columns back from each line’s end, skipping wrap padding. Only [selection endpoints](Tests/MoonPrismTests/LiveSelectionLengthTests.swift) need conversion between columns and UTF-16 offsets, including positions within a glyph. This keeps the intended occurrence even when a repeated prefix scrolls out of history. A start at a soft wrap belongs to the next row, an end to the previous row. Height changes transfer rows between the screen and history. The alternate page clips columns in place. If eviction or clipping removes any selected text, the array is cleared to avoid returning a partial selection.

For actions on visible text, sample `viewportClips` with the cells and `viewportJoins`. A row can have a missing beginning even after deletion separated it from its predecessor. Its ending can continue below the viewport or into hidden columns. A consumer can decline a proposed path touching either clipped edge. Repainting over a detached prefix without first erasing it can leave that beginning uncertain.

The [live decoder](Sources/MoonPrism/LiveParser.swift) accepts UTF-8 with replacement, common C0 and ESC actions, cursor motion and addressing, region scrolling, insert/delete, erase, saved cursor, delayed wrap, basic SGR with indexed and RGB colors, alternate pages, application cursor keys and bracketed paste mode. It answers status, position, primary device attributes and text-area size queries. Titles, bells and selected notification and status reports become host proposals. OSC 52 produces a host proposal. The host validates clipboard requests and owns consent and delivery. Unsupported strings such as DCS are discarded. CSI accepts up to 512 parameter bytes and 64 values of at most 65,535 each. Text OSC commands are limited to 4,096 bytes. For Kitty notifications (OSC 99), the decoder forwards up to 5,122 raw bytes after the command delimiter. This covers 1,024 metadata bytes, the separator, 4,096 encoded bytes and one overflow byte. The host can then discard a corrupt assembly through its matching completion. Excessive string nesting discards input until cancellation or end of stream.

[DEC Special Graphics](Tests/MoonPrismTests/LiveGraphicsTests.swift) maps printable ASCII to Unicode at print time. Both banks start as ASCII. `ESC ( 0` designates graphics in G0 and `ESC ) 0` in G1. Use `B` in place of `0` to restore ASCII. SI selects G0 (the default) and SO selects G1. Saved cursor rendition includes both banks and their selection. SGR reset leaves them unchanged. UTF-8 text outside ASCII and control-string payloads are never translated.

[Background-color erase](Tests/MoonPrismTests/LiveBackgroundEraseTests.swift) uses the current SGR background alone for erased cells and blanks introduced by scrolling or inserting and deleting cells and lines. `viewport()` includes the resulting colors. Hosts using `viewportContent` can paint `viewportBackgrounds` in viewport coordinates after drawing the text. These runs add no characters to a reading, export or selection. A later write beyond a gap makes the intervening blanks part of the text.

An untouched row retains its original paint bounds when a narrower viewport clips it. During reflow, trailing paint moves with the final fragment and stops at its new right margin. It never creates a row. [Repainting padding](Tests/MoonPrismTests/LiveBackgroundEditTests.swift) preserves the backing text and its selection. Reprinting the same text replaces the original cells.

[Horizontal tabs](Tests/MoonPrismTests/LiveTabTests.swift) start with stops every eight columns, at 9, 17 and so on. HT advances one stop. CSI Ps I advances Ps stops and CSI Ps Z goes back Ps stops. Counting excludes the current column. A missing or zero count means one. Movement stays on the current row, stops at the page edge and cancels pending wrap without writing cells.

ESC H sets a stop at the cursor. CSI g or CSI 0 g clears that stop and CSI 3 g clears all stops. Both pages share the stops. Narrowing hides stops beyond the right edge until the page widens. A full reset restores the defaults.

[Mode requests](Tests/MoonPrismTests/LiveModeQueryTests.swift) use DECRQM. For example, `ESC [ ? 2004 $ p` asks whether bracketed paste is on. The final p produces one reply, `ESC [ ? 2004 ; 1 $ y` for set, 2 for reset or 0 for an unrecognized mode. Spaces here separate the bytes for readability. Repeated requests get repeated replies.

The ANSI form queries insert mode (4). The private form queries application cursor keys (1), origin (6), wrap (7), cursor visibility (25), the active page (47, 1047, 1049), mouse tracking (9, 1000, 1002, 1003), focus reporting (1004), SGR mouse coordinates (1006) and bracketed paste (2004). The three page numbers report the same active page. Setting a tracking mode replaces the previous one and resetting any tracking mode turns tracking off. A request needs exactly one numeric parameter. Malformed requests and other intermediates have no effect.

[Mouse reporting](#replay-mouse-input) follows the active tracking mode and coordinate encoding. OSC 8 sets untrusted hyperlink metadata on subsequently printed cells until a closing OSC 8. The host chooses whether to offer a link. Reading and export contain only the displayed text.

Supply keyboard focus changes with `focus(_:)` or replay them with `.focus`. A session starts focused. The host can set the initial state before launch. With mode 1004 enabled, losing focus produces an `ESC [ O` reply and gaining focus produces `ESC [ I`. Repeated observations of the same focus produce no reply. Neither report counts as user input.

A shell can opt in to a [prompt click](Tests/MoonPrismTests/LiveCommandHistoryTests.swift) with OSC 133. A click on input marked by `B` or `I` on the cursor row proposes a single SGR press for `click_events=1` or cursor keys for `cl=line`. The latter requires a run of visible single-width cells. A click before the input, during scrollback or after submission has no effect. Pass the zero-based cell to `encode(.promptClick(column:row:))`. Apply the proposed bytes as one input only if the host accepts them.

The [report tests](Tests/MoonPrismTests/LiveParserReportTests.swift) cover the OSC 7501 capability query, matching its BEL or ST terminator, and the OSC 133 prompt markers used to clear active attention. The host validates status fields and supplies the observed foreground group.

For attention reports, Moon Prism tracks the current prompt row on the normal page. A repeated primary `OSC 133;A` on that row is a repaint. Submission (`C` or `D`) and switching pages retire that position. A secondary marker can still belong to the existing group. The literal `OSC 133;P` marks a position without reporting a fresh prompt.

For [command navigation](Tests/MoonPrismTests/LiveCommandHistoryTests.swift), `hasPrompt` checks the active document and `commands` lists surviving prompt positions in command order. Each position moves with the marked cells through scrollback and reflow. A matching `C` followed by `D` completes a command. A missing or invalid decimal exit status leaves `status` unknown. Only nonempty output with both boundaries at column zero has an `outputRows` range. The host decides whether that range fits its selection. Erasing a completed prompt, evicting its row or resetting the terminal removes its entry. Alternate-page markers are ignored.

Full-page scrolling, line insertion and deletion, and [resize](Tests/MoonPrismTests/LivePromptResizeTests.swift) follow the prompt row independently of the cursor and the reader. Scrolling inside partial margins leaves the prompt at its screen position. A resize emits no report. If the row is discarded or rewrapped into the middle of another row, the next primary A counts as fresh.

The [width rules](Sources/MoonPrism/LiveGlyph.swift) use one or two columns per visible glyph and cap a cluster at 128 UTF-8 bytes. Ambiguous widths use one column. Font shaping and terminal-specific emoji widths are outside this contract. A presentation selector following a resize can narrow a glyph in place without undoing a prior wrap.

The separate `Screen` experiments below keep strict rejection and original-write evidence. The live parser must recover from unsupported input and projects styled, variable-width cells. It shares height placement and reading logic with the experiments. Live readings preserve text without promising that the original writes survived. See [transport and lifecycle tests](Tests/MoonPrismTests/LiveSessionTests.swift) and [command tests](Tests/MoonPrismTests/LiveCommandTests.swift).

### Full reset and source compatibility

A full terminal reset (RIS, `ESC c`) emits one `LiveEffect.reset` when the `c` arrives. Deliver each reset in order with status reports, even when multiple resets arrive in one read. Moon Rabbit clears all program attention records at that point. A fresh prompt clears only working and blocked reports. An explicit OSC 7501 clear remains a status report. Erasing history and switching pages emit no reset.

Adding `.reset` to the public `LiveEffect` enum requires clients with exhaustive switches to handle the new case.

### Predict an exchange and test it

Use [`LiveSession.replay`](Sources/MoonPrism/LiveReplay.swift) to run a script against a copy. It calls the same decoder and page operations as the live host. Give it observed or hypothetical child bytes, input requests with a host admission decision, resizes, scrolling or history clears. Each observation gets one group of proposed effects, even when that group is empty. Compare predictions at the step where the answer is due. The returned state can start another branch.

```swift
// Given a running session at six columns and two rows.
let prefix = session.replay([.output(Array("abc\u{1b}[18".utf8))])
let finish = LiveObservation.output([116])  // t completes the size query
let resize = LiveObservation.resize(try #require(LiveSize(columns: 4, rows: 3)))
let early = prefix.state.replay([resize, finish])
let late = prefix.state.replay([finish, resize])
#expect(prefix.effects == [[]])
#expect(early.effects == [[], [.reply(Array("\u{1b}[8;3;4t".utf8))]])
#expect(late.effects == [[.reply(Array("\u{1b}[8;2;6t".utf8))], []])
#expect(early.state.viewport() == late.state.viewport())
```

A key can have different wire bytes at two points in the same stream. The host resolves shortcuts, word motion and composed text. [Moon Prism](Sources/MoonPrism/LiveKey.swift) encodes cursor keys, navigation keys and F1–F12. A bare cursor key uses the last complete application-cursor setting. Modified keys include their xterm modifier parameter in either mode. Existing byte requests still use `.input([120], admitted: true)` and pattern matches still receive `[UInt8]`. Exhaustive switches over `LiveObservation` must also handle `.key`.

```swift
// Given a running session in normal cursor mode.
let up = LiveObservation.key(.up, admitted: true)
let run = session.replay([
    .output(Array("\u{1b}[?1".utf8)), up, .output([104]), up, up,
])
#expect(run.effects == [
    [], [.input([27, 91, 65])], [], [.input([27, 79, 65])], [.input([27, 79, 65])],
])
```

### Replay mouse input

At live output, [Moon Prism](Sources/MoonPrism/LiveMouse.swift) follows the active [xterm tracking mode](https://invisible-island.net/xterm/ctlseqs/ctlseqs.html#h3-X10-compatibility-mode). Mode 9 (X10) reports only left, middle and right button presses, without modifiers. It leaves wheel events local. Mode 1000 reports presses, releases and wheel steps. Mode 1002 adds drags. Mode 1003 also reports unpressed motion. Motion requires a change of cell after the last admitted pointer report. The host reserves local gestures, then supplies a `LiveMouseSample` with zero-based column and row.

| Encoding | Press and motion | Release |
| --- | --- | --- |
| Legacy (1006 off) | `ESC [ M` and three raw bytes. Add 32 to the button code and each one-based coordinate. Coordinates saturate at 223 before encoding. | Same format with button code 3. |
| SGR (1006 on) | `ESC [ <` and the decimal button code, column and row separated by semicolons, then `M`. Coordinates are one-based across the full grid. | Keep the button code and end with `m`. |

The coordinate encoding is independent of the tracking mode, including X10. Both formats clamp positions to the grid first. Left, middle and right use codes 0, 1 and 2. Motion adds 32, with code 35 for an unpressed move. Wheel presses use 64 for up and 65 for down. In modes 1000, 1002 and 1003, Shift, Alt and Control add 4, 8 and 16.

Inspect `mouseAction(_:)` and apply the decision to the same continuation before another event. A `.local` action leaves selection to the host when tracking is off, the reader is in history or the child has stopped. Consume `.ignored` without writing. For `.report(bytes)`, call `applyMouse(_:admitted:)` with the writer’s actual decision. A refused press cannot start a drag. A refused release still ends the physical gesture. Call `cancelMouse()` when the host loses the gesture. A focus loss or change of page, grid size, viewport offset, tracking mode or encoding also cancels it.

```swift
// Given a running session at live output with at least four columns and two rows.
let press = LiveMouseSample(.press(.left), column: 2, row: 1)
let drag = LiveMouseSample(.drag(.left), column: 3, row: 1)
let run = session.replay([
    .output(Array("\u{1b}[?1002;1006h".utf8)), .mouse(press, admitted: true),
    .mouse(drag, admitted: false), .mouse(drag, admitted: true), .mouse(drag, admitted: true),
])
let moved = LiveEffect.input(Array("\u{1b}[<32;4;2M".utf8))
#expect(run.effects == [[], [.input(Array("\u{1b}[<0;3;2M".utf8))], [moved], [moved], []])
```

Replay records a route in `mouseActions` for each `.mouse` observation. Unpressed motion produces a passive `.reply`. Button reports produce `.input`. Use `.cancelMouse` for host cancellation. See the [wire tests](Tests/MoonPrismTests/LiveMouseTests.swift) and [replay tests](Tests/MoonPrismTests/LiveMouseReplayTests.swift).

### Replay wheel steps

Use `.wheel` for signed whole lines (positive up) at a zero-based cell. For modifiers, use `.trackpad` with a `LiveWheelSample`. Use `.scroll(by:)` for an explicitly local action such as Page Up. `wheelReport(lines:column:row:modifiers:)` proposes up to 500 presses per event. A nil result leaves scrolling to the host.

```swift
// Given a running 6×2 session with history, at live output with tracking off.
let up = LiveObservation.wheel(lines: 1, column: 2, row: 1, admitted: true)
let pending = session.replay([.output(Array("\u{1b}[?1000;1006".utf8))])
let enable = LiveObservation.output([104])  // h completes the mode change
let early = pending.state.replay([up, enable])
let late = pending.state.replay([enable, up])
#expect(early.effects == [[], []])
#expect(early.state.scrolledBack == 1)
#expect(late.effects == [[], [.input(Array("\u{1b}[<64;3;2M".utf8))]])
#expect(late.state.scrolledBack == 0)
```

A single event that starts in history stays local even if it reaches live output. Otherwise `wheelReport` checks the current modes and clamps the cell to the current rectangle. Each report is one input proposal. Declining it preserves the proposal and leaves the viewport in place. Local movement needs no admission. The [wheel tests](Tests/MoonPrismTests/LiveWheelReplayTests.swift) move the event across every byte of the mode change.

Run `swift test --filter LiveKeyTests` for the [key examples](Tests/MoonPrismTests/LiveKeyTests.swift) and `swift test --filter LiveReplayTests` for byte scripts. The [examples](Tests/MoonPrismTests/LiveReplayTests.swift) also split a UTF-8 character, cursor query and title at every byte boundary. A declined key can still produce an input proposal. A key returns a scrolled viewport to live output only if admitted. Supply an echo separately if the child would echo the key. Launch, end and close belong to the chosen continuation. The replay holds no PTY, performs no writes and records no live session.

Swift string equality treats canonically equivalent spellings as equal. Compare UTF-8 bytes when the exact spelling matters. A prediction can check proposed replies. A separate controlled child must establish receipt.

### Replay fractional movement and momentum

Record each [wheel sample](Sources/MoonPrism/LiveWheelSample.swift), including zero-distance phase changes. Supply the vertical delta and row height in the same integer units. In the example below a row spans twelve units. The fingers travel seven units and momentum supplies the last five. The session keeps signed distance left after whole rows, so reversing direction cancels only unspent distance.

```swift
// Given a running session with SGR mouse reporting enabled at live output.
func move(_ delta: Int, _ phase: LiveWheelSample.Phase) -> LiveObservation {
    let sample = LiveWheelSample(
        delta: delta, unitsPerLine: 12, phase: phase, target: .cell(column: 2, row: 1))
    return .trackpad(sample, admitted: true)
}
let lifted = session.replay([move(7, .began), move(0, .ended)])
let coast = lifted.state.replay([move(5, .momentumBegan)])
let fresh = lifted.state.replay([move(5, .began)])
#expect(lifted.effects == [[], []])
#expect(coast.effects == [[.input(Array("\u{1b}[<64;3;2M".utf8))]])
#expect(fresh.effects == [[]])
```

- Momentum begins with the remaining direct movement. Supply each observed momentum event in order. Replay uses no timer or inferred deceleration. The last momentum event contributes its delta before the fraction expires.
- A fresh gesture, cancellation or change in units per line discards the old fraction. Cancellation and nonpositive heights contribute no movement. Unphased samples share distance only with consecutive unphased samples of the same scale.
- The sample completing a row selects the cell, viewport, modes and admission decision. Supply `.local` for Shift-scroll. Declining a report still spends those whole lines. A later sample in the same gesture can take a different route.

Call `applyWheel(_:)` once per sample. It applies a local scroll and returns the sample, requested action and resulting reader offset. A scroll can request five lines and move only two at the history limit. For a proposed report, submit its bytes for admission and call `input(_:)` only on acceptance. Hosts that apply local scrolling themselves can use the lower-level `consumeWheel(_:)` instead.

To reproduce a gesture, keep the starting session and supply each `.trackpad` observation with the actual admission decision. Include intervening child output, resizes and other observations in order. A copy made at lift retains the fraction and any partial control sequence. Compare `replay.wheelSteps` with the live steps. It contains one entry per wheel or trackpad observation, including zero-distance transitions. A scroll up and back can leave the same final viewport and empty effects as two idle events. See the [trackpad tests](Tests/MoonPrismTests/LiveTrackpadTests.swift).

### Test which read produces a report

Two identical reports can hide a timing error. The [prompt tests](Tests/MoonPrismTests/LiveParserReportTests.swift) move to column 1 of the bottom row and send `A X A A` without spaces. Each `A` is `OSC 133;A` terminated by BEL or ST. The first marker opens a prompt. After the printable `X`, the second marker scrolls the page and opens a new prompt even with zero scrollback. The third repaints that prompt and stays silent.

1. Mark the byte offsets just after the first and second terminators in the input. Include any leading CRLF pairs in those offsets.
2. Start a fresh session for each cut from zero through the full byte count. Expect one report in the first read for each marked offset at or before the cut. Expect the remaining reports in the second read. Compare each array separately, including repeats and empty arrays.
3. Send `CSI 6n` after both reads. Expect the bottom row, column 1. This checks the cursor independently of the reports.

For example, on a one-row page with BEL, put the first 17 bytes in the first read and the last 8 in the second. Expect two reports followed by none. To challenge the test in a disposable copy, compute the row in [`promptBoundary`](Sources/MoonPrism/LiveTerminal.swift) before the line feed. Each read now produces one report. The total still matches, but both assertions should fail. Restore the code and rerun `swift test --filter LiveParserReportTests`.

### Test a single reflow pass

Run `swift test --filter LiveReflowTests` from this package. The [session tests](Tests/MoonPrismTests/LiveReflowTests.swift) narrow 1,000 columns to 37. Predict the visible cells and the next `CSI 6n` reply independently for 1,000 ASCII letters and for 250 copies of `a界e` with U+0301 on the e. The wide glyph occupies two slots and the accent adds none. Keep the original session to check that resizing a copy leaves it unchanged.

The [pass check](Tests/MoonPrismTests/LiveReflowPass.swift) supplies a lazy row and records each index in the ranges requested by the emitter. Expect exactly `0..<1000` in order, including the continuation slots. For every emitted piece, try projecting each insertion position, including pending wrap at the end. Record every successful projection before the next piece can overwrite it. Expect exactly `0...1000` in order. A cut belongs to the following piece, even when a wide glyph leaves a gap.

Challenge each assertion separately in a disposable copy. Insert `_ = take(0..<1)` before the loop in [the layout](Sources/MoonPrism/LivePageLayout.swift) to duplicate a visit. Restore it, then change `target < source.upperBound` to `<=` in [the projection](Sources/MoonPrism/LivePageProjection.swift) to project a cut twice. The final cursor can still look right. Restore the control and rerun the tests.

The [fragment tests](Tests/MoonPrismTests/LiveFragmentTests.swift) check storage reuse without a clock. A split can share its original cells, and adjacent fragments of the same buffer can rejoin. Edit a wide glyph on the second row, widen again and check the text of both the edited session and the original snapshot. Also check the exact UTF-8 spelling and UTF-16 positions of disjoint selections across multiple pages of repeated text.

The [drag tests](Tests/MoonPrismTests/LiveDragTests.swift) move a cut a few columns at a time. A fragment normally gets a separate copy when its backing holds more than four times its cell count. A continuation can share the preceding row’s contiguous buffer until the next reflow or restoration to the live screen. Evicting that predecessor leaves the oldest row’s identity intact so a selection can follow it. A row with a complete first buffer can also share a smaller second buffer. Further joins extend the second run.

The [viewport tests](Tests/MoonPrismTests/LiveHistoryViewTests.swift) compare repeated reads against the document and expected styled cells. Scroll one line to reuse overlapping rows, edit the visible live suffix, then evict rows while the reader stays at the top. The unpadded view keeps at most one screen of history. The original rows still determine whether a selection survives.

The [view reuse tests](Tests/MoonPrismTests/LiveViewReuseTests.swift) hold a previous frame through a resize. Reflow can change physical row numbers above the reader. At each visible offset, both runs must still have the same buffers and slice bounds before the session can reuse the old display cells. A `LiveDocument` snapshot keeps the source rows and reader position without retaining those display arrays.

The [storage tests](Tests/MoonPrismTests/LiveCellStorageTests.swift) follow a selection as two branches independently move the same live row into history. Larger arrays get an immutable owner that keeps their cell count close at hand for resizing. The branches can have different owners while still sharing the original array. Repainting even the same bytes on one branch must leave the other branch intact and stop a selection from rebasing onto the replacement. Cells printed under one OSC 8 command share its destination, including across separate input reads.

The [continuation tests](Tests/MoonPrismTests/LiveContinuationTests.swift) exercise cuts through wide glyphs. For large rows, the owner also remembers which columns might continue a wide glyph. Positions 32 cells apart share a bit. A clear bit skips a read of the original array. A set bit always requires checking the cell itself.

## Keep and follow

The same two deletions move the watched text and then destroy its first letter. The reader keeps both letters. You can copy this example under [MIT-0](LICENSES/MIT-0.txt).

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 James Lopez
SPDX-License-Identifier: MIT-0
-->

```swift
import MoonPrism

let screen = try Screen(rows: [Array("ABC".utf8)])
let start = try screen.stream()
let watch = try start.board.watch(row: 0, columns: 1..<3)
let sample = String(decoding: start.board.rows[0][1..<3], as: UTF8.self)
let reading = Reading.capture(sample, byteLimit: 2)

let shift = try screen.feed(Array("\u{1b}[P".utf8), from: start)
let moved = watch.follow(to: shift.state.board.at, via: shift.edits)
let remove = try screen.feed(Array("\u{1b}[P".utf8), from: shift.state)
let outcome = watch.follow(to: remove.state.board.at, via: shift.edits + remove.edits)

if case .live(let span) = moved { print(span.columns) }  // 0..<2
if case .lost(let edit) = outcome { print(edit.to.depth) }  // 2
if case .retained(let value) = reading { print(value.text) }  // BC
```

<!-- SPDX-SnippetEnd -->

Capture accepts an already projected string, preserving its exact Unicode spelling including whitespace and distinguishing nil from empty. The reader owns selection and search. A reading carries no reference to a live process, screen or action.

## Keep a visible excerpt

For a viewport, use `Reading.capture(rows:byteLimit:)` with the physical rows of a single observation in top-to-bottom order. The host supplies one `ReadingCell` per column in logical order.

- Use `.blank` for unwritten columns and wide continuations. Interior gaps become spaces. Each row loses its unwritten suffix, and the excerpt loses trailing empty rows. Cursor position and visibility have no effect.
- Use `.text(" ")` for a printed space, even at the margin. Text retains its exact UTF-8 spelling. Empty text counts as a blank.
- Use `.concealed(wide:)` for a masked glyph without passing its spelling. It contributes one space per occupied column. A wide glyph consumes a second column only when the next cell in the same row is blank.
- Mark a `ReadingRow` with `continuesPrevious: true` for a soft wrap. Other row boundaries produce a newline. The first observed row may start midline.

Both capture methods reject an oversized reading whole. The budget counts projected UTF-8 content bytes. A host can supply rows lazily from a fixed observation so excess rows need no conversion once the limit is exceeded.

The [viewport examples](Tests/MoonPrismTests/ReadingRowTests.swift) include a wide glyph wrapping after a blank or a printed space. A host must know which occurred for that distinction to survive. The excerpt cannot establish what preceded a clipped line or which writes survived. Supplying observed glyphs and widths here does not extend the stream interpreter's grammar.

## What can be replayed?

- A `Screen` serially assigns distinct identities to accepted edits. Keep it with one owner. A saved `StreamState` carries the board, cursor, wrapping mode, pending wrap, printed prefixes and partial parser state needed to continue on that screen. Feed the same parent twice to create siblings. Each intentional write creates a new edit.
- Supply the same inputs in the same order to a fresh screen to reproduce rows, node numbers and ordered events. Cuts are scoped to the issuing screen. Node numbers alone cannot join histories. Depth counts edits on one branch.
- Supply a complete path to `Watch.follow`. It returns the surviving range, the first destructive edit, or the first gap in the evidence. A matching glyph written over the original still destroys that occurrence. Keep paths only for the intervals you need. A caller can advance a watch step by step. With several active watches, compute `let path = step.edits` once per step and share that value. Accessing the property separately for each watch repeats the filtering work.
- The host chooses when to invoke an action between bytes. Consume `StreamStep.events` in order. Replies are proposed bytes. The engine never writes to a process. Replaying a result should not send duplicate replies. If a branch changes a reply, subsequent child output is an external assumption.

## Where did this text begin?

On a 19-column screen, `https://example.org` fills the last cell. In delayed wrap mode, printing `/guide.txt` next continues the URL. Inserting CRLF first starts a separate line. After the hostname scrolls away, both boards show the same path. Even the ordered cell operations agree. Only the interpreter saw what caused the move to column zero.

Ask `try state.lineStart(row: 0, prefixLength: 10)` about those ten cells in the same observation. The [branching example](Tests/MoonPrismTests/LineStartTests.swift) illustrates three answers.

| Answer | Evidence |
|---|---|
| `.visible(row: r)` | The printed prefix starts on row `r`, possibly above the requested row. |
| `.clipped` | The prefix traces back to a wrap across the top of the retained board. |
| `.unknown` | The visible writes are insufficient to trace the prefix. A board seeded with bytes alone starts here. |

Use a zero-based row and a length from one through the column count. Invalid bounds throw `ScreenError.invalidAddress`. The requested cells must have been printed at their current columns in order from the left edge. Erase and character deletion remove evidence for the affected cells. Repainting only the slash establishes its own beginning. The untouched suffix still predates that slash, so the ten-cell answer is unknown until enough text has been rewritten in order.

Tracing a wrap through a visible predecessor requires an unchanged printed prefix through the right margin in force at the crossing. Replacing that row breaks the join. Once the predecessor scrolls off, the surviving write still tells us it crossed the missing edge. The interpreter keeps bounded evidence per row. It does not retain evicted text or replay a log to answer the question.

This query describes the current printed prefix. Use a watch to follow an original occurrence across edits. A host deciding whether to offer a link must still recognize the whole candidate and apply its own interaction policy. A known beginning alone cannot establish a complete destination or authorize an action.

## What followed this prefix?

On a blank eight-column board, printing `/file` and printing `/file ` leave identical cells. A third history prints `/file.`, moves back and overwrites the period with a space. All three have the same visible beginning. Only the second establishes that a space followed the path in the same uninterrupted run.

Ask `try state.lineEnding(row: 0, prefixLength: 5)` at the observation of interest. Bounds match `lineStart`. The answer describes what followed those cells on this row. It can be known even if an earlier part of the run has scrolled away.

| Answer | Evidence |
|---|---|
| `.printed(byte)` | The next column retains the next byte of the same run. The consumer decides whether that byte is a delimiter. |
| `.lineFeed` | LF followed the prefix, possibly after CR. The row has received no further edits. |
| `.screenWrap` | The next print crossed the full width. Its first cell still survives on the row below. |
| `.marginWrap` | The same crossing happened at a narrower right margin. |
| `.unknown` | The evidence is insufficient. Examples include seeded cells, blank padding, a pending wrap and a replaced successor. |

The prefix must have been printed from column zero without interruption. Cursor reports and transport boundaries preserve the run. Addressing, changing margins and editing interrupt it. An earlier intact pair of printed cells can still establish what followed the first. When considering a multirow candidate, check its beginning, each crossing and its final boundary separately.

The [line-ending tests](Tests/MoonPrismTests/LineEndingTests.swift) produce the same rows `AAAAEFGH` and `I` three ways. Printing all nine letters in order gives `.screenWrap` after eight. Inserting CRLF there gives `.lineFeed`. Printing `EFGH` first on the right, then `AAAAI` within a four-column margin, gives `.marginWrap` after four and `.unknown` after eight. Joining entire rows in the third case would insert unrelated text into the run. Resetting the margin later preserves evidence of the original crossing.

## Export a retained history

Start with a fresh screen of unwritten spaces and call `try screen.stream(scrollbackLimit: 100)`. This starts at home with delayed wrap. The limit counts previous physical rows in addition to the live board. Zero retains only the board. A seed containing other bytes is rejected. Only the caller can establish that the initial spaces were unwritten.

Feed supported bytes from the start of the session. Call `try step.state.scrollbackExport(byteLimit: 65536)` at an observation of interest. The result contains the complete retained UTF-8 bytes, including separators, or the request throws. An ordinary stream has no recording. A negative limit is invalid. Storage grows with the live cell count and actual retained rows. Keeping older states can keep their rows alive.

The [export tests](Tests/MoonPrismTests/ScrollbackTests.swift) cover three distinctions.

- Automatic scrolling retains the departing row. Explicit deletion discards it. Older rows fall out in arrival order. Export starts directly with the oldest retained row even if its beginning has been lost.
- Join a continuation across a full screen edge. Each logical line ends at its last written cell. Preserve interior gaps and printed spaces, even across a reflow boundary. Use LF for other boundaries, including a narrow margin wrap. Keep trailing blank rows and append one final LF if any bytes have accumulated. One unwritten row gives zero bytes and two give two LFs.
- An LF can break a join without editing either row. Repainting can preserve a join while destroying a watched write. Exporting the spelling of a clipped line leaves `lineStart` board-relative. Neither an excerpt nor a list of edits can reconstruct the recording.

Recording accepts a stricter subset of the grammar below. After setting a margin width, or enabling or disabling margins while a wrap is pending, explicitly home or address the cursor before any other non-margin instruction. Terminals can disagree on cursor position in that interval. A rejected feed leaves the parent usable for branching. If capturing a particular stream, abandon that capture on rejection. Skipping the rejected bytes would describe a different history.

The independent recording experiments use synthetic streams and do not observe or store application sessions. Live Moon Prism panes use the active page's own export.

## Resize a recording

Resize between feeds. Continue with the returned step’s `state`, or branch again from the previous continuation. Use a stream started with `stream(scrollbackLimit:)`, even if the budget is zero. Ordinary boards lack the evidence that distinguishes unwritten cells from printed spaces.

| Observed change | Call |
|---|---|
| Width only | `try screen.resize(columns: 2, from: state)` |
| Height only | `try screen.resize(rows: 2, from: state)` |
| Both dimensions together | `try screen.resize(columns: 2, rows: 2, from: state)` |

Each changed dimension accepts 1 through 65,535. One changed rectangle issues one `.reflow` edit, with the destination `columns` and `rows`. An unchanged size on the owning screen emits nothing. Disable horizontal margins and resolve any required cursor address before changing size. A refusal consumes no identities. A reflow needs the recording, so applying its edit directly to a board throws.

### Change the height

Height alone keeps physical rows and columns intact. Shrinking uses spare rows at the bottom first. These include untouched initial rows below the first and blank rows added to fill a larger board. Addressing a spare row or asking for the cursor position leaves it reusable. Advancing onto it, printing even a space, erasing or deleting there commits that row and any preceding ones. A top-row removal creates an ordinary blank. If more rows must go, move the oldest visible rows into bounded history. Growing returns the newest history in order, then adds spare rows at the bottom. A lost prefix stays lost.

[Print `ABCDEFG\r\nZ`](Tests/MoonPrismTests/HeightTests.swift) at six columns and three rows. Put the cursor either on the second row or the third, then shrink to two. Both show `G` and `Z`. With one history row available, both still save `ABCDEFG\nZ\n` and recover the original board on growing back. With zero history, only `G\nZ\n` remains.

The cursor moves with its physical row. If the row leaves the board, clamp to the nearest edge and cancel any pending wrap. A surviving row keeps its pending wrap, every watched cell and its print evidence. A restored row carries its text, gaps and wrap joins. Its original print evidence is unknown. A watch that left the board remains lost.

### Change both dimensions

Supply both dimensions together for a single observation. Rewrap directly at the destination width and consume spare bottom rows as needed before clipping to the new height and history limit. In the [geometry tests](Tests/MoonPrismTests/GeometryTests.swift), `ABCD` fits a six-column, one-row board and a two-by-two board. A direct resize preserves the word with zero history. For two distinct observations, keep their order. Seeing two columns at the old height first evicts `AB` before the board can grow.

### Change the width

The [cursor-placement test](Tests/MoonPrismTests/ResizeTests.swift) starts with a six-column, three-row screen and two rows of available history. Print `ABCDEFG` and put the cursor either inside the wrapped text or on the blank row below it. Both placements give the same layout and file at each width.

| Width | Previous rows | Visible rows, without padding | Export |
|---|---|---|---|
| 6 | None | `ABCDEF`, `G`, blank | `ABCDEFG\n\n` |
| 2 | `AB`, `CD` | `EF`, `G`, blank | `ABCDEFG\n\n` |
| 6 again | None | `ABCDEF`, `G`, blank | `ABCDEFG\n\n` |

Moon Prism lays out the text before placing the cursor. Cursor placement does not determine whether a paragraph reflows. The engine joins full-width continuations, preserves hard breaks and splits each retained line at the new width. It keeps the newest physical rows that fit. Widening can bring history back onto the board, but cannot recover evictions. If fewer rows remain than the board height, the engine appends blank rows. Those rows contribute to the exported line endings while present. On a later width change, unused fill rows give way to returning text before anything is evicted. Width alone preserves the original screen’s blank rows. Once a height reduction removes an untouched initial row, growing adds fresh fill in its place if no history returns. For example, writing `ABCD` on a two-by-two screen, widening to four columns, then returning to two restores both original rows even with zero history.

- **Cursor and input.** Carry the insertion offset within the line, counting a pending wrap as one position past the last cell. At the exact end of a full line, keep the cursor in the final cell with a wrap pending. Clamp a position in excess padding to the last column and a position above the board to the top row. If the cursor was on a fill row that no longer fits, it lands on the bottom row. A partial control sequence continues at the new geometry for every resize.
- **Following.** A width change issues one `.reflow` edit. Include it in the path. A [watch on `CDEF`](Tests/MoonPrismTests/ReflowWatchTests.swift) can split into `CD` and `EF` and later reunite. Read `watch.spans` in order. The original `row` and `columns` properties describe the first fragment. Losing any cell to history, eviction or discarded padding ends following, even if its spelling later returns. The edit stores coordinates without keeping the text.
- **Print evidence.** A new row boundary cannot establish where a program printed a character. Width changes clear the old prefix evidence. `lineStart` and `lineEnding` return `.unknown` until subsequent writes establish an answer.

## Supported grammar

The following grammar applies to the strict `Screen` experiments. See [live sessions](#live-sessions) for the streaming decoder.

Boards are nonempty rectangles of printable ASCII bytes. API coordinates are zero-based. Column ranges are half-open. The direct edit API and the incremental parser share one board implementation.

| Input | Effect |
|---|---|
| Printable ASCII | Write one cell and advance. The wrapping mode controls the right margin |
| CR | Return to column zero |
| LF | Move down one row, scrolling at the bottom. Keep the column |
| `ESC [ H` | Home the cursor |
| `ESC [ r ; c H` | Address an in-bounds cursor using positive decimal coordinates starting at one, without leading zeros |
| `ESC [ ? 69 h` / `ESC [ ? 69 l` | Enable horizontal margins / disable and restore full width |
| `ESC [ 1 ; n s` | With margins enabled, set a width of two through the screen width and home the cursor |
| `ESC [ 2 K` | Erase the current row |
| `ESC [ M` | Delete the top row when on row zero |
| `ESC [ P` | Delete one character and fill the rightmost cell with a space |
| `ESC [ 6 n` | Emit a cursor report at that point in the event stream |

Use `screen.stream()` for the default `.saturating` mode. Additional writes at the right margin overwrite that cell. With `screen.stream(wrap: .delayed)`, writing the last cell sets `state.wrapPending`. The next printable byte starts at column zero on the next line. Moving to the last column alone never arms a wrap. Cursor reports use the visible position and leave the pending wrap intact, as do empty chunks and partial sequences. CR, LF, cursor addressing, margin controls, erase and both deletions cancel it.

This subset of [horizontal margins](https://invisible-island.net/xterm/ctlseqs/ctlseqs.html) fixes the left edge at column zero. While narrowed, the interpreter rejects addressing outside the width, erase, both deletions and any LF or wrap requiring a partial-width scroll. A rejected operation never scrolls unrelated cells.

Scrolling emits a `.deleteTopRow` edit that moves all surviving rows up and inserts a blank bottom row. A wrapped write at the bottom therefore emits two edits, scroll then put. The [multiline tests](Tests/MoonPrismTests/MultilineTests.swift) follow a path through both edits and beyond the top of the screen. Supply the complete path for the interval being checked, even when a scroll leaves the displayed text unchanged. Discarding an older interval means a later query across it may return `.unknown`.

Spaces between control sequence tokens are for readability. LF and CR are accepted only between completed instructions. A valid prefix can end anywhere. A malformed or unsupported chunk throws and commits no edits or replies for that call. Prior successful calls stand, so chunk invariance applies to supported streams only. Temporary storage grows with edits and replies in the supplied chunk. Each removal has an ordered slot, but the plan keeps sparse cell masks only for rows that can still enter history at commit.

This is an experimental subset. Keep arbitrary PTY traffic on an established terminal backend. There is no alternate screen, Unicode cell layout, rendering, PTY or persistent checkpoint format yet.

## Origin and license

Moon Prism continues the original Swift experiment from `terminal-engine` at commit `4e1ff385e8f9392f48ab71cf187cccfc962c2185` (multiline execution), following `a217aba7f3cd61e0b5c5839b5a7e14d60f458144` (first implementation). The import renamed `TerminalEngine` and its tests and split operations to meet the host repository's lint rules. Use those original revisions for historical studies that import `TerminalEngine`. Develop new capabilities here in `Packages/MoonPrism`. Moon Rabbit uses `LiveSession` in every pane.

Copyright (c) 2026 James Lopez. The original experiment had no license file. This distribution places the package, tests and documentation under the [Mozilla Public License 2.0](LICENSE) (`MPL-2.0`), except for the marked Swift example above. The standard MPL secondary license provisions apply.

Contributions follow the license of the files or marked example they change. Preserve notices and verify permission before moving code across this boundary. Keep GPL-only application and adapter code outside the package. See the [engineering guidance](AGENTS.md) and [Mozilla's distribution FAQ](https://www.mozilla.org/en-US/MPL/2.0/FAQ/).
