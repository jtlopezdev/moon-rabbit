# Moon Rabbit

Moon Rabbit is a macOS terminal emulator designed to work well with minimal configuration. It opens your login shell and uses native window and tab controls. Its first performance priority is keeping typing responsive while a command streams output.

The app is a small Swift and AppKit wrapper around SwiftTerm, which handles terminal emulation, rendering, and local terminal I/O. Pure Swift functions decide how to label a tab or which waiting session to focus. AppKit code reads the current state, passes it to those functions, and applies the result.

## Using the terminal

Each session keeps up to 20,000 lines of scrollback and leaves the output visible after the shell exits.

New shells inherit the app’s SSH agent socket (`SSH_AUTH_SOCK`) and locale (`LANG` and `LC_*`). When `LANG` is unset or empty, the shell starts with `en_US.UTF-8`. The terminal supplies `TERM` and `COLORTERM`.

Press ⌘N for a new window, ⌘T for a new tab, and ⌘F to search the focused pane’s scrollback. New tabs and split panes use the focused pane’s local shell directory when available and start in the account’s home directory otherwise.

Press ⌘D to split a tab into two side-by-side sessions. Click a pane or choose **Window > Focus Other Pane** to switch. ⌘W closes the focused pane, and the window’s close button closes the whole tab. Closing or quitting checks each affected session for live work.

Left Option sends Meta shortcuts to terminal programs. Right Option types symbols and accents from the current macOS keyboard layout. Use either Option key with Left Arrow, Right Arrow, or Delete for word editing. Press ⌘⌥O to toggle Meta for text keys in the focused pane.

In the **View** menu, choose **Previous Prompt** or **Next Prompt** to move through marked shell prompts in the focused pane. **Select Last Command Output** selects the newest marked output with text in that pane. Press ⌘C to copy it. These commands require existing shell integration that emits OSC 133 prompt and command marks.

Use ⌘+ or ⌘= to increase text size in the focused pane, ⌘− to decrease it, and ⌘0 to reset it to 13 points. Closing or quitting asks for confirmation when an affected session has a foreground job, a blocked agent, or uncertain foreground activity.

Ordinary paste is immediate. Pasting text that the terminal considers unsafe asks for confirmation. A program in the focused pane can request one-time access to clipboard text. Programmatic clipboard writes are allowed only from the focused pane in the key window.

Drag a file from Finder into a terminal pane to paste its path. To attach a screenshot to an interactive Codex CLI prompt, drop a PNG or JPEG from Finder or drag the floating macOS screenshot thumbnail into the pane running Codex. When `[Image #1]` appears, add your message and press Return. Drop images one at a time to attach several to the same prompt.

Choose one of the five Sailor Senshi themes from **View > Theme**. Your choice applies to every window, tab, and split pane and is remembered when you reopen the app.

| Theme | Senshi | Light / dark background | Focus edge and Needs Input badge | Result Ready badge |
| --- | --- | --- | --- | --- |
| **Moon Rabbit** (default) | Usagi · Moon | Pearl lilac / midnight blue | Gold edge, rose rabbit | Four-point star |
| **Mercury Mist** | Ami · Mercury | Ice blue / deep navy | Tidal teal edge, periwinkle droplet | Ripple |
| **Mars Afterglow** | Rei · Mars | Blush / dark plum | Ember edge, orchid flame | Ember |
| **Jupiter Clover** | Makoto · Jupiter | Pale mint / pine | Clover green edge, dusty pink clover | Leaf |
| **Venus Ribbon** | Minako · Venus | Apricot cream / twilight indigo | Amber edge, blue bow | Heart |

When macOS switches appearance, open windows update their theme colors. Programs can set their own foreground and background colors, and the title bar follows the focused pane’s background. Indexed colors use SwiftTerm’s standard ANSI colors and the xterm 256-color cube and grayscale ramp. Program-defined palette entries and truecolor output carry across theme changes. With two or more tabs, the standard macOS tab bar appears below it.

Tab titles use the standard macOS system font. Programs and scripts can report status using the [OSC 7501 Program Status Protocol](https://www.superlogical.com/rex/docs/build/program-status). Moon Rabbit shows **Result Ready** when either pane receives a `done` report on its root record. The result stays marked until that pane forwards a key press, paste, or pointer input, the program updates or clears the report, or a fresh session starts. Switching tabs, clipboard replies, terminal output, and title animations leave the badge alone.

**Needs Input** takes priority when a program in either pane reports that it’s waiting for you. Press ⌘⇧U to jump to the next waiting pane across tabs and windows. Moon Rabbit asks for confirmation before closing a waiting pane. Automatic cleanup uses the local job in the foreground when Moon Rabbit parses the report. The badge clears when that job ends and the shell takes over, including in stock zsh. When the shell already has the terminal, or the report comes through a running SSH or tmux session, clearing depends on a program or shell report.

To use voice input in a local terminal program, start listening with the program’s own voice command or shortcut. Allow microphone access for Moon Rabbit when macOS asks. You can change that permission in **System Settings > Privacy & Security > Microphone**.

## Run locally

Release builds require a Mac with Apple silicon and macOS Tahoe 26.0 or later. Run `make tools` before opening `MoonRabbit.xcodeproj` in Xcode to prepare the pinned dependencies. Select the shared `MoonRabbit` scheme and press ⌘R.

## Development checks

```sh
make tools
make check
```

Use a Mac with full Xcode, Git, and Python 3.10 or later. `make tools` installs the pinned SwiftLint binary under `.build/` and verifies its SHA-256. It also prepares the pinned SwiftTerm checkout with the clipboard, program-status, and host-color patches in `Config/`. GitHub Actions uses Xcode 26.6.

Run `make check` before calling a change ready. CI runs the same command. It checks formatter and linter behavior, lints all first-party Swift, and runs the shared scheme’s Debug tests with coverage. It checks the microphone usage description in both app builds and verifies the Release app’s name, icon, executable architecture, and minimum macOS version. The scheme starts an AppKit test host whose fixtures launch their own child processes. Build logs, the test result bundle, and coverage are under `.build/check.*/`. Successful runs also keep `Moon Rabbit.app` there.

The [Makefile](Makefile) includes an optional Codex CLI smoke test. It runs Codex in stock zsh with a temporary profile and a loopback mock model. It checks badge behavior at startup, turn completion and acknowledgment, screenshot attachments, ⌘⇧U, answering and canceling a question, and returning to the shell. The test prints the path to its logs under `.build/`.

Debug and Release share `Config/Quality.xcconfig`. Keep the SwiftTerm revision, patches, and SwiftPM lockfile in version control. Every enabled lint finding and every build warning fails the check. The same formatting and lint rules apply to first-party Swift source and tests. For a reviewed false positive, scope the exception to `this`, `next`, or `previous` and include the reason after ` - ` on the directive line.

| Automated gate | Requirement |
| --- | --- |
| Compiler and build | Swift 6 isolation, warnings as errors, and a check for warnings in the Xcode log |
| SwiftLint limits | Cyclomatic complexity ≤ 5 (including switch cases), function body ≤ 25 lines, closure body ≤ 15, type body ≤ 150, file ≤ 250, parameters ≤ 5 |
| Architecture lint rules | Reject AppKit, Cocoa, SwiftUI, and SwiftTerm imports in policy, and reject `@unchecked Sendable` and `nonisolated(unsafe)` in first-party Swift |
| First-party executable-line coverage | ≥ 95% overall, ≥ 90% per source file, and 100% for every file in `Sources/Policy/` |

SwiftLint counts body lengths according to its rule definitions. Coverage uses Xcode’s integer line counts before rounding. A missing source file in the report or zero executable lines overall fails the check.

Reviewers also check that each function has one responsibility, each mutable value has one owner, and tests exercise each meaningful policy outcome. See [AGENTS.md](AGENTS.md) for those design principles.

Pull requests to `main` must pass the GitHub Actions `quality` job. New commits
cancel superseded runs on the same pull request. The job summary reports test and
coverage results. Failed runs retain available logs and Xcode result bundles for
seven days. Use **Actions > Quality > Run workflow** to include the pinned Codex
smoke test on demand. PRs affecting agent integration, tab badges and selection,
SwiftTerm patches, or the smoke harness also run it against the loopback model.

### Comparing typing latency

**Actions > Typing latency > Run workflow** compares the selected ref with a
baseline on one Apple silicon runner. Pull requests that change the benchmark,
the SwiftTerm revision or patches, or the session adapter also produce a comparison.
Both apps are optimized Release builds. The same probe runs them in base, head,
head, base order with eight warmup keystrokes and 60 measured keystrokes per run.

A controlled PTY child scrolls text below a reserved row. Each alternating key
travels through the app's normal key-event path. The child echoes it on a colored
band, and ScreenCaptureKit observes that band in the composited Moon Rabbit window at
up to 60 frames per second. The reported latency includes frame sampling and
callback delivery. CPU includes the in-process measurement probe. Throughput is
scroll payload accepted by the PTY per second. The job records the grid size,
both commits, median and p95 latency, CPU, throughput, and individual samples.
Use repeated comparisons to establish variability before setting a merge threshold.

To compare two local ad hoc Release builds, run
`python3 scripts/latency/compare.py "/path/to/base/Moon Rabbit.app" "/path/to/head/Moon Rabbit.app" results`
from a logged-in Mac desktop. Use a new results directory and leave the benchmark
windows visible and undisturbed for all four runs.
