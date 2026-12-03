# Moon Rabbit

Moon Rabbit is a terminal for Mac with familiar windows and tabs. It opens your usual shell and is built to keep up with your typing, even while a command fills the screen with output.

## Run locally

You’ll need a Mac with Apple silicon and macOS Tahoe 26 or later. To build Moon Rabbit from source, install the full version of Xcode, Git, and Python 3.10 or later.

```sh
git clone https://github.com/jtlopezdev/moon-rabbit.git
cd moon-rabbit
make tools
open MoonRabbit.xcodeproj
```

In Xcode, select the **MoonRabbit** scheme and press **⌘R** to build and open the app.

## Using the terminal

Run a build in one pane and keep the other free for commands, or open a tab for each thing you’re working on. New tabs and splits start in the folder you’re in when Moon Rabbit can find it, and in your home folder otherwise.

| To do this | Press |
| --- | --- |
| Open a new window | ⌘N |
| Open a new tab | ⌘T |
| Open a second terminal side by side | ⌘D |
| Search output in the current pane | ⌘F |
| Make text bigger | ⌘+ or ⌘= |
| Make text smaller | ⌘− |
| Reset text size | ⌘0 |
| Close the active pane | ⌘W |

Click a pane or choose **Window > Focus Other Pane** to switch. In a split tab, **⌘W** closes just the active pane. The window’s close button closes the whole tab. Moon Rabbit asks before closing or quitting when a command is running in the foreground, a tool is waiting for you, or it can’t tell whether closing would interrupt work. Each pane keeps up to 20,000 lines you can scroll back through, even after the shell exits.

### Choose a theme

Pick **Moon Rabbit**, **Mercury Mist**, **Mars Afterglow**, **Jupiter Clover**, or **Venus Ribbon** from **View > Theme**. Every theme follows your Mac’s light or dark appearance. Moon Rabbit remembers your choice and uses it in every window, tab, and pane.

### See when a tool needs you

When a tool supports status updates, look for them in the window title or on a tab.

- **Needs Input** means a tool is waiting for you. Press **⌘⇧U** to jump to the next waiting pane, even in another window.
- **Result Ready** means a tool finished a task. Switching tabs leaves the badge in place. It clears when you send input to that pane, the tool updates or clears its status, or a fresh session starts.

### Paste text, drop a file, or attach a screenshot

Drop a file from Finder into a pane to paste its path. When you’re running Codex CLI, drop a PNG or JPEG into the Codex pane to attach it to your prompt. You can also drag in the floating macOS screenshot thumbnail. When `[Image #1]` appears, add your message and press Return. Drop images one at a time to attach several.

Most text pastes right away. If you see **Paste this text?**, Moon Rabbit is asking before sending text it flagged as unsafe. If a program asks to read your clipboard, choose **Allow Once** to let it read the current contents. Programs can write to the clipboard from the focused pane in Moon Rabbit’s active window.

### Use voice input

If a local terminal program supports voice input, use that program’s shortcut to start listening. Allow microphone access for Moon Rabbit when macOS asks. You can change it later in **System Settings > Privacy & Security > Microphone**.

<details>
<summary>Keyboard and shell details</summary>

- **Option keys.** Right Option types symbols and accents from your Mac keyboard layout. Left Option sends Meta shortcuts to terminal programs. Either Option key works with Left Arrow, Right Arrow, or Delete for word editing. Press **⌘⌥O** to switch how Option works for text keys in the current pane.
- **Find earlier commands.** If your shell is set up to mark prompts and command output (OSC 133), use **Previous Prompt**, **Next Prompt**, or **Select Last Command Output** in the **View** menu. Press **⌘C** to copy the selected output.
- **Shell environment.** New shells inherit the app’s SSH agent socket (`SSH_AUTH_SOCK`) and locale settings (`LANG` and `LC_*`). Moon Rabbit defaults `LANG` to `en_US.UTF-8` when it’s empty or unset, and supplies `TERM` and `COLORTERM`.
- **Program status.** The [program status protocol](https://www.superlogical.com/rex/docs/build/program-status) explains how tools report when they’re waiting or have finished. A waiting badge clears when a local foreground job exits and the shell takes over. When the shell is already in control, or the job is running through SSH or tmux, the badge depends on an update from the tool or shell.

</details>

If something goes wrong or you have an idea for Moon Rabbit, [open a GitHub issue](https://github.com/jtlopezdev/moon-rabbit/issues).

## Development checks

```sh
make tools
make check
```

Run `make check` before submitting a change. The same check runs on GitHub and must pass before a pull request merges into `main`. It checks Swift formatting, lint, tests, coverage, and the Debug and Release app bundles. Find the logs, test results, and coverage under `.build/check.*/`. A successful run also saves a copy of `Moon Rabbit.app` there.

<details>
<summary>Build tools, quality gates, and the Codex smoke test</summary>

`make tools` installs the pinned SwiftLint binary under `.build/`, verifies its SHA-256, and prepares the pinned SwiftTerm checkout with the clipboard, program-status, and host-color patches in [Config](Config/). GitHub Actions uses Xcode 26.6.

Moon Rabbit uses Swift and AppKit for window and pane management and SwiftTerm for the terminal itself. [AGENTS.md](AGENTS.md) describes the project’s design and review rules.

`make check` verifies that formatting and lint detect known violations, then checks all first-party Swift. The Debug tests run in an AppKit test host and launch their own child processes. Both app bundles must include a microphone usage description. The Release bundle must also have the correct name, icon, executable architecture, and minimum macOS version.

Debug and Release share [Quality.xcconfig](Config/Quality.xcconfig). Keep the SwiftTerm revision, patches, and SwiftPM lockfile in version control. Every enabled lint finding and build warning fails the check. Apply the same rules to app and test code. For a reviewed false positive, scope the lint exception to `this`, `next`, or `previous` and follow the directive with ` - ` and the reason.

| Automated gate | Requirement |
| --- | --- |
| Compiler and build | Swift 6 isolation, warnings as errors, and a check for warnings in the Xcode log |
| SwiftLint limits | Cyclomatic complexity ≤ 5 (including switch cases), function body ≤ 25 lines, closure body ≤ 15, type body ≤ 150, file ≤ 250, parameters ≤ 5 |
| Architecture lint rules | Reject AppKit, Cocoa, SwiftUI, and SwiftTerm imports in policy, and reject `@unchecked Sendable` and `nonisolated(unsafe)` in first-party Swift |
| First-party executable-line coverage | ≥ 95% overall, ≥ 90% per source file, and 100% for every file in `Sources/Policy/` |

SwiftLint counts body lengths according to its rule definitions. Coverage uses Xcode’s integer line counts before rounding. The check fails if a source file is missing from the report or the report has no executable lines.

Run `make test-codex` to check the Codex CLI in stock zsh using a temporary profile and a local mock model. It exercises startup badges, turn completion and acknowledgment, screenshot attachments, **⌘⇧U**, answering and canceling a question, and returning to the shell. The test prints its log directory under `.build/`.

In GitHub Actions, choose **Quality > Run workflow** to include the pinned Codex smoke test on demand. The workflow also runs it for changes to agent integration, tab badges and selection, SwiftTerm patches, or the smoke-test harness. New commits cancel the previous run for the same pull request. The job summary reports test and coverage results, and failed runs keep available logs and test result bundles for seven days.

</details>

### Comparing typing latency

Choose **Actions > Typing latency > Run workflow** to compare a branch with a baseline on the same Apple silicon runner. The report shows how long a key takes to appear on screen, how much CPU the app uses, and how much output the terminal accepts per second. Changes to the benchmark, the SwiftTerm revision or patches, or the session adapter also trigger a comparison.

<details>
<summary>How the benchmark works and how to run it locally</summary>

Both apps are optimized Release builds. The same probe runs them in base, head, head, base order, with eight warmup keystrokes and 60 measured keystrokes per run.

A controlled PTY child scrolls text below a reserved row. Each alternating key travels through the app’s normal key-event path. The child echoes it on a colored band, and ScreenCaptureKit observes that band in the composited Moon Rabbit window at up to 60 frames per second. The latency measurement includes frame sampling and callback delivery. CPU includes the in-process measurement probe. Throughput is scroll output accepted by the PTY per second. The job records the grid size, both commits, median and p95 latency, CPU, throughput, and individual samples. Use repeated comparisons to establish variability before setting a merge threshold.

To compare two local ad hoc Release builds, run this from a logged-in Mac desktop.

```sh
python3 scripts/latency/compare.py "/path/to/base/Moon Rabbit.app" "/path/to/head/Moon Rabbit.app" results
```

Use a new results directory and leave the benchmark windows visible and undisturbed for all four runs.

</details>
