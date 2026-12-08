# <img src="docs/images/moon-rabbit-icon.png" alt="" width="48" height="48"> Moon Rabbit

Moon Rabbit is a terminal for Mac with familiar windows and tabs. It opens your usual shell.

![Moon Rabbit in dark mode, with a gold Result Ready star on Build, a pink Needs Input rabbit on Review, and side-by-side build and Git panes in Trail Notes.](docs/images/moon-rabbit-terminal.png)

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

| To do this | Press |
| --- | --- |
| Select a tab by its position | ⌘1–⌘8 |
| Select the last tab | ⌘9 |
| Clear the focused pane’s scrollback and keep its live screen | ⌘K |
| Export the focused pane’s scrollback and screen to a text file | ⌘⇧S |
| Use selected terminal text as the Find query | ⌘E |
| Open a second terminal side by side | ⌘D |
| Open a second terminal below the first | ⌘⇧D |
| Move keyboard focus to the other pane | ⌘⇧O |
| Jump to the next pane that needs input, across tabs and windows | ⌘⇧U |
| Toggle Option as Meta for text keys in the current pane | ⌘⌥O |

- **Tabs and panes.** New tabs and splits start in the current folder when Moon Rabbit can find it, or your home folder otherwise. In a split tab, **⌘W** closes the active pane. The window’s close button closes the whole tab.
- **Opening a folder.** Drop a folder onto Moon Rabbit’s Dock icon or run `open -a "Moon Rabbit" /path/to/folder` to start a shell there in a new window. Pass a file to open its parent folder.
- **Renaming tabs.** Choose **Window → Rename Tab…** to set a name that stays put as you switch panes or the shell updates its title. Clear the name to return to automatic naming.
- **Reopening tabs.** Quitting saves the active window’s tabs, their order and names, the selected tab, and each pane’s folder. It also preserves the direction of each split and which pane had focus. On launch, Moon Rabbit opens fresh shells and uses your home folder for any unavailable folder. Close the last window to start with a single tab next time.
- **Output and running commands.** Each pane keeps up to 20,000 lines of past output, even after the shell exits. Moon Rabbit asks before closing or quitting if a command is still using the pane, a tool is waiting for you, or closing might interrupt work.
- **Terminal bells.** A bell from an inactive pane marks its tab until you view that pane. An unread bell also requests Dock attention once when Moon Rabbit is in the background.
- **Themes.** Choose **Moon Rabbit**, **Mercury Mist**, **Mars Afterglow**, **Jupiter Clover**, or **Venus Ribbon** from **View > Theme**. Moon Rabbit remembers your choice across windows and follows your Mac’s light or dark appearance.
- **Terminal font.** Choose a monospace font installed on your Mac from **View > Terminal Font**. Moon Rabbit remembers the family across launches and keeps each pane’s text size when you change it.
- **Secure Keyboard Entry.** Choose **Moon Rabbit > Secure Keyboard Entry** to protect keystrokes from system event monitors while a terminal pane has keyboard focus. A dash in the menu means protection is suspended or a change is pending. The setting starts off each time you launch Moon Rabbit.

### See when a tool needs you

When a tool supports status updates, look for them in the window title or on a tab.

- **Needs Input** means a tool is waiting for you.
- **Result Ready** means a tool finished a task. Switching tabs leaves the badge in place. It clears when you send input to that pane, the tool updates or clears its status, or a fresh session starts.

Choose **Moon Rabbit > Enable Desktop Notifications…** to request permission. Moon Rabbit can send a notification for a new **Needs Input** or **Result Ready** status when the app is in the background. Click a notification to return to its pane while it’s open. Manage alerts in **System Settings > Notifications**.

Terminal programs can send alerts with OSC 9, OSC 777, or Kitty OSC 99. These alerts use the same permission and appear when their pane is out of view. OSC 99 supports title and body text in plain UTF-8 or the independently decodable Base64 chunks sent by `kitten notify`, with up to 2,048 total text bytes per message. To try a terminal alert, run a command below and switch to another pane, tab, or app before it finishes.

```sh
sleep 3; printf '\033]9;Build complete\007'
sleep 3; printf '\033]777;notify;Build;All tests passed\007'
sleep 3; printf '\033]99;;All tests passed\033\\'
```

### Clipboard, files, and voice input

- **Clipboard.** Moon Rabbit asks before sending text it flags as unsafe. If a program asks to read the current clipboard contents, choose **Allow Once**. Programs can copy to the clipboard from the focused pane in the active window.
- **File paths.** Drop a file from Finder into a pane to paste its path.
- **Relative file links.** When the local shell hasn't reported its directory, Command-click a detected relative path to review the full path before opening it.
- **Codex screenshots.** In a pane running Codex CLI, drop a PNG, a JPEG, or the floating macOS screenshot thumbnail. When `[Image #1]` appears, add your message and press Return. Drop one image at a time to attach several.
- **Voice input.** If a local program supports voice input, start listening with its own shortcut and allow microphone access when macOS asks. Manage access in **System Settings > Privacy & Security > Microphone**.

<details>
<summary>Keyboard and shell details</summary>

- **Option keys.** Right Option types symbols and accents from your Mac keyboard layout. Left Option sends Meta shortcuts to terminal programs. Either Option key works with Left Arrow, Right Arrow, or Delete for word editing.
- **Find earlier commands.** If your shell marks prompts and output (OSC 133), choose **Previous Prompt** or **Next Prompt** from **View**. Choose **Select Last Command Output** to select recent output for copying. **Jump to Last Failed Command** uses the shell's command start and exit status markers to find the latest failure still in scrollback. A new prompt supersedes an unfinished command, including when entering a nested shell. If an exit marker supplies a shell ID, an earlier marker for that command must supply the same ID.
- **Shell history integration.** Moon Rabbit loads prompt markers in the zsh login shells it starts. Fish 4 or later supplies its own markers. In Bash, run the bundled hook in a Moon Rabbit session or add the command to your Bash login profile after configuring your prompt. Bash 4.4 and later support command output selection and failed-command history. The Bash included with macOS supports prompt navigation.

  ```bash
  source "/Applications/Moon Rabbit.app/Contents/Resources/ShellIntegration/history.bash"
  ```
- **Shell environment.** New shells inherit the app’s SSH agent socket (`SSH_AUTH_SOCK`) and locale settings (`LANG` and `LC_*`). Moon Rabbit defaults `LANG` to `en_US.UTF-8` when it’s empty or unset, and supplies `TERM` and `COLORTERM`.
- **Program status.** The [program status protocol](https://www.superlogical.com/rex/docs/build/program-status) explains how tools report when they’re waiting or have finished. A waiting badge clears when a local foreground job exits and the shell takes over. When the shell is already in control, or the job is running through SSH or tmux, the badge depends on an update from the tool or shell.

</details>

If something goes wrong or you have an idea for Moon Rabbit, [open a GitHub issue](https://github.com/jtlopezdev/moon-rabbit/issues).

## Preview builds and releases

Maintainers can request a preview ZIP from **Actions > Quality**. The [release guide](docs/releases.md) covers preview downloads, signing, testing the final download, and publishing a stable version.

## Development checks

For fast feedback, run `make test-policy` to test the Swift policy directly. Run `make test-swiftterm` for standalone parser and command-history tests against the pinned, patched SwiftTerm dependency. Both commands share their test files with the full suite and reuse local build caches.

```sh
make tools
make check
```

Run `make check` before submitting a change. GitHub requires the same check before merging into `main`. Find logs, test results, coverage, the successful Release app, and its dSYM under `.build/check.*/`.

<details>
<summary>Build tools, quality gates, and the Codex smoke test</summary>

`make tools` installs the pinned SwiftLint binary under `.build/`, verifies its SHA-256, and prepares the pinned SwiftTerm checkout with the patches in [Config](Config/). GitHub Actions uses Xcode 26.6.

Moon Rabbit uses Swift and AppKit for window and pane management and SwiftTerm for the terminal itself. [AGENTS.md](AGENTS.md) describes the project’s design and review rules.

`make check` tests the development rules against fixtures, checks all first-party Swift, and type-checks policy independently of the app. The Debug tests run in fresh AppKit test hosts and launch their own child processes. The check matches the recorded results against every selected test before merging coverage. It launches the Release app in a sandbox with in-memory preferences and a fixture shell, then verifies that the app creates its menu and displays the shell's title in a real terminal window. It also runs the terminal host event regressions in an optimized build with coverage disabled. The Debug and packaged Release bundles must include a microphone usage description. The Release bundle must also have the correct name, category, icon, executable architecture, and minimum macOS version.

Debug and Release share [Quality.xcconfig](Config/Quality.xcconfig). Keep the SwiftTerm revision, patches, and SwiftPM lockfile in version control. Every enabled lint finding and build warning fails the check. Apply the same rules to app and test code. For a reviewed SwiftLint false positive, scope the exception to `this`, `next`, or `previous` and follow the directive with ` - ` and the reason.

| Automated gate | Requirement |
| --- | --- |
| Compiler and build | Swift 6 isolation, warnings as errors, and a check for warnings in the Xcode log. An independent policy type check enables strict memory safety. |
| SwiftLint limits | Cyclomatic complexity ≤ 5 (including switch cases), function body ≤ 25 lines, closure body ≤ 15, type body ≤ 150, file ≤ 250, parameters ≤ 5 |
| Swift source rules | The syntax checker rejects formatter suppressions, unchecked concurrency, and empty Swift Testing functions. In policy it allows Swift, Foundation, and CoreGraphics imports, rejects writable global and type properties, and flags common reads of ambient clock, randomness, and platform state. |
| First-party executable-line coverage | ≥ 95% overall, ≥ 90% per source file, and 100% for every file in `Sources/Policy/` |

SwiftLint counts body lengths according to its rule definitions. Coverage uses Xcode’s integer line counts before rounding. The check fails if a source file is missing from the report or the report has no executable lines.

Run `make test-codex` to check the Codex CLI in stock zsh using a temporary profile and a local mock model. It exercises startup badges, turn completion and acknowledgment, screenshot attachments, **⌘⇧U**, answering and canceling a question, and returning to the shell. The test prints its log directory under `.build/`.

In GitHub Actions, choose **Quality > Run workflow** to include the pinned Codex smoke test on demand. The workflow also runs it on pull requests that change application sources, shell integration, SwiftTerm patches, project settings, or the smoke fixtures and harness. CI reuses the Debug test build from the same Quality run for the smoke test. New commits cancel the previous run for the same pull request. The job summary reports test and coverage results, and failed runs keep available logs and test result bundles for seven days.

</details>

### Performance diagnostics

When investigating performance, use **Actions > Typing latency > Run workflow** to compare a branch with a baseline on the same Apple silicon runner. Changes to the benchmark, the SwiftTerm revision or patches, or the session adapter also trigger a comparison.

<details>
<summary>How the benchmark works and how to run it locally</summary>

The probe runs optimized Release builds in base, head, head, base order, with eight warmup keystrokes and 60 measured keystrokes per run. A child process scrolls text and echoes each keystroke in a reserved band. ScreenCaptureKit observes the visible window at up to 60 frames per second, so latency includes frame sampling and callback delivery.

The report includes the active renderer, grid size, median and p95 visible echo latency, app CPU use (including the probe), and PTY throughput. GitHub Actions records both commits and saves the individual samples. Repeat comparisons to measure variability.

To compare two local ad hoc Release builds, run this from a logged-in Mac desktop with Xcode set to a toolchain that includes Swift 6.3 or later.

```sh
python3 scripts/latency/compare.py "/path/to/base/Moon Rabbit.app" "/path/to/head/Moon Rabbit.app" results
```

Use a new results directory and leave the benchmark windows visible and undisturbed for all four runs.

</details>

## License

Copyright (c) 2026 James Lopez. Moon Rabbit is licensed under the GNU General Public License, version 3 or any later version (`GPL-3.0-or-later`). See [LICENSE](LICENSE). This applies to the original Moon Rabbit code, tests, build scripts, SwiftTerm patch contributions, and project assets.

Moon Rabbit includes [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) under the MIT license. The download ZIP includes the SwiftTerm license and [third-party notices](LICENSES/) for Ghostty, libsixel, and Unicode data used by SwiftTerm. The `Source` folder in the ZIP contains the source for that build. To build from it, open a terminal in `Source` and start with `make tools` in [Run locally](#run-locally).
