# Developing Moon Rabbit

Moon Rabbit uses Moon Prism for every terminal session, AppKit for presentation and interaction, and a [native macOS transport](../Sources/PTY/) for the shell and PTY. See the project’s [design and review rules](../AGENTS.md).

## Development checks

Run `make tools` once to install the pinned SwiftLint binary under `.build/` and verify its SHA-256. With Python 3.10 or later, run **`make check`** for local validation. Plain `make` does the same. Neither takes keyboard focus, sends desktop input or opens Moon Rabbit. Find logs under `.build/check.*/`. [Coverage thresholds](../README.md#development-checks)

| While working on | Local checks |
| --- | --- |
| Policy or engine | `make test-policy` or `make test-moon-prism` |
| Formatting, source rules or independent policy compilation | `make lint` |
| Local AppKit controls, terminal keys, Find, clipboard or pane behavior | [`make test-hosted-accessibility`](#accessibility-checks) uses hidden windows and local events |
| A change ready for review | `make check` runs Moon Prism, policy, tooling fixtures and source checks. For app, dependency, resource or test changes it also compiles the Debug and accessibility test targets and checks the isolated host. |

Bare `scripts/check` runs the tooling, source and conditional build steps. Both app builds stop at `build-for-testing`. GitHub Quality runs the full native suite, measures app coverage and runs Release probes on its own desktops. A local pass does not establish app coverage or native focus behavior.

### Ship it with Codex

“Ship it” covers the agreed change through merge into `main`. For a draft or review-only request, leave the PR open with auto-merge off.

1. **Check the change.** Inspect the full diff against `main`, leave unrelated work out and run `make check` plus any focused tests. Push the topic branch and open or update its PR. Describe the behavior, test results and anything still awaiting CI. Apply [one release label](releases.md#classify-pull-requests-while-reviewing-them).
2. **Get a review.** Opening a ready PR or marking a draft ready triggers Codex review when [automatic review](https://chatgpt.com/settings/code-review) is enabled. Check the bot’s summary for the current commit. If no review starts, comment `@codex review`. Wait for a completed review even when there are no findings.
3. **Address findings and failures.** Investigate review threads and failed checks. Fix confirmed issues, explain any disagreements and rerun affected tests. Disable auto-merge before pushing a fix or updating from `main`. Repeat the review for the new commit.
4. **Merge and verify.** Once findings are addressed, confirm the PR still points to the reviewed commit. Enable squash auto-merge if checks are pending, or squash merge that commit if GitHub allows it. Respect required checks and approvals. Monitor the PR until GitHub reports it merged and return the PR link and merge commit. If blocked, report the outstanding requirement.

### When a test needs the desktop

Prefer the hidden host and CI. For a specific keyboard, pointer, focus or accessibility issue that needs local reproduction, run `make desktop-plan`. It only reads Git and lists matching audit methods with the files that selected them. For example, changing `Sources/TerminalPanePickerCell.swift` qualifies the picker audit. When the desktop is free and you want that interaction, run **`make test-desktop TEST=testSwitchPaneAccessibility`**. The test can move the pointer and type into the active app. Run one at a time.

The [selector](../scripts/local_checks.py) compares the working tree against `HEAD`, including staged and unstaged edits, deletions, both sides of renames and nonignored new files. To include committed changes, set `MOON_RABBIT_BASE` to the same base commit for both commands. Only explicit UI sources and each audit's own test file qualify. Unmapped changes go to CI. An empty plan, missing method or stale selection cannot start the full suite. The check validates the selection again after building and requires the exact method to pass in Xcode's result.

### Full native checks

Reserve broad local runs for a deliberate CI replay on an available desktop. Prefix **only that command** with `MOON_RABBIT_ALLOW_DESKTOP=1`. For example, `MOON_RABBIT_ALLOW_DESKTOP=1 make check-full` runs Moon Prism, Debug, all UI audits and Release, regardless of changed files. This opt-in also applies to the individual interactive phases and agent smokes below. Never export it in a shell profile. Direct Xcode actions such as **⌘U** bypass the command-line safeguards.

Leave the Mac unlocked for foreground tests. Copy routing exercises the installed menu in an active app with a key window. On a locked desktop the terminal can be the first responder in a visible window while the host stays inactive.

You can leave the installed app open during checks. Ordinary Debug runs and tests use `local.moonrabbit.debug` with their own preferences. The hidden accessibility command builds a separate agent for each checkout. The optimized test host uses `local.moonrabbit.optimized-tests`. The packaged app keeps `io.github.jtlopezdev.moonrabbit`. If an older retained build fails the identity check, rebuild it with `MOON_RABBIT_ALLOW_DESKTOP=1 bash scripts/check --debug-only --retain-debug-build`.

Debug tests run in fresh AppKit hosts and launch their own child processes. Debug and optimized runs share the [partitioner](../scripts/partition_tests.py). A window test reserves at least two of the 48 slots in its host, since AppKit animations can outlast a method and exhaust the workers serving PTY writes. The check matches the recorded results against every selected test before merging coverage.

When several tests exercise the same interaction, give each independent scenario a row in `@Test(arguments:)`. Use a table for [inputs and expected bytes](../Tests/TerminalNativePasteTests.swift) or a product of independent choices for [routes and interruptions](../Tests/TerminalSharingRaceTests.swift). Keep dependent steps and intermediate assertions in the same row. [FixtureScope](../Tests/Support/FixtureScope.swift) cleans up each row separately.

Let the specification describe what varies. For example, [menu rules](../Tests/TerminalMenuInventoryTests.swift) generate validation, enabled state and accessibility checks across every modal and split combination. The [notification tests](../Tests/TerminalNotificationTests.swift) cross the point of interruption with the action that invalidates the request. Keep expected results independent of the implementation under test.

Xcode selects the whole method. Keep hidden and foreground scenarios separate. Register each generated family once in the [test inventory](../scripts/optimized_tests.py) with its exact method signature and `rows=` count. Use `OPTIMIZED` for Release coverage, `HIDDEN_ONLY` for reviewed hidden window tests outside Release and `DEBUG_FAMILIES` for the remaining families. Use `hidden(...)` only for a reviewed `TerminalWindowTests` method. The runner discovers the dedicated hidden suite directly. Full discovery checks for missing families. Each row reserves a slot, plus one per window method. The [result check](../scripts/check_test_results.py) requires that many distinct passing argument names. Use short, distinct arguments such as the page names in [Find](../Tests/PrismFindTests.swift).

After building the Debug tests, `scripts/check` type-checks the app without `Sources/Prism/`, `Sources/PTY/` or access to the terminal engine. It substitutes only the session and private server factories. The window and pane code and the process watch used by close confirmation must compile in Debug, Release and the accessibility fixture. A negative control checks that the compiler rejects an adapter-only view.

`scripts/check` disables coverage for Release builds. It inspects the shipping executable for LLVM profile counters and coverage maps before moving the app for packaging, including in `--release-build-only` mode. The optimized terminal tests build a separate host at the same path, so the check inspects that executable again. Find the two section listings in `release-executable.log` and `release-test-executable.log`.

The full check launches the Release app in a sandbox with in-memory preferences and a fixture shell. It verifies the update menu against the configured feed, legacy theme migration, workspace access, terminal title and shared selection commands. It checks the bundle identity, folder type, single-instance setting, category, icon, microphone purpose, architecture and minimum macOS version. A disposable test app exercises folder routing and verifies that opening another copy reuses the running process. The probe leaves notification permissions and Finder’s default handlers unchanged.

### Run Moon Rabbit

After `make tools`, use the **MoonRabbit** scheme and press **⌘R** for Debug, or run `make build` for Release. Both include Keep, Ask and Check. The command prints the paths to **Moon Rabbit.app** and its dSYM. It runs the packaging checks. GitHub Quality runs the full test suite.

The Release app uses the installed app’s identity, settings and saved workspace. Let your commands finish and quit Moon Rabbit before opening a new build, since macOS can reuse a running copy. Check **About Moon Rabbit** for the source revision. Restoring a layout starts fresh shells.

With the terminal focused, **Edit > Copy** and **⌘C** read the current selection at dispatch, even after the shell exits. Copy preserves printed spaces, joins soft wraps and masks concealed cells. It does not use the reading size limit.

Selecting only a layout separator at a wrap can yield no text. Moon Rabbit explains an empty selection with **Nothing Copied** and a rejected pasteboard write with **Copy Failed**. The app never retries or restores stale data over another writer.

#### Keep a reading while a command runs

To keep a reference while the terminal changes, focus the terminal and choose one of the following commands.

- **Edit > Keep Visible Text** (⇧⌘K) keeps the current viewport, including when scrolled back. Moon Prism joins soft wraps, keeps printed spaces and gaps between characters, and masks concealed cells with spaces. Moving the cursor past the last text adds no padding or empty lines.
- **Edit > Keep Selection** keeps the current selection on the displayed page. An expired or empty selection opens no reader. Neither command writes to the clipboard.

Moon Prism accepts at most 1 MiB of UTF-8 per reading and rejects larger samples whole. This bounds the retained text. Each read-only window holds independent plain text in memory, even if the original pane closes. Readers contain no live links or terminal styling and are excluded from workspace restoration.

Use ⌘F, ⌘G, ⇧⌘G, ⌘E and ⌘C for case-sensitive literal search and Copy within a reader. For wide tables, turn off **Wrap lines** (⌥⌘L) to scroll horizontally in that window. This changes only how the reader lays out the text. Line breaks already present in the sample remain. Close the reader with ⌘W.

You can ask about a smaller part of a kept reading. Select one passage or press Return on a search result, then choose **Edit > Ask About Selection…** (⇧⌘A). The question opens in the original terminal tab. Use **Show in Kept Text** to see that passage in its original context. Closing the reader leaves the draft intact. If the tab has closed or cannot host a draft, use Copy. Keep separate selections available for Copy and start with a continuous reading for Ask.

#### Share a selection with an agent

1. **Select a few lines.** Click **Ask** in the title bar or press **⇧⌘A**. The question is optional. **Share Selection…** in Edit or the selection menu opens the same draft with focus on the excerpt. Both actions freeze just the selected text. Neither sends input or changes the clipboard.
2. **Check the contents.** Look for secrets. **Exact prompt** shows the complete question, instructions, local reference and numbered lines. **Escape** returns to the terminal. **⌥⌘A** moves between the current draft's question and the terminal. You can keep typing in the shell while the draft remains open.
3. **Choose how to share.** **Copy for Agent** (⌘Return) copies the prompt. Ordinary **Copy** (⌘C) still copies the selected text. In a split, **Choose Pane** lets you pick a running job without pasting anything. If you were editing the question, continue typing where you left off. You can also focus the receiving CLI and choose **Window > Use This Pane for Drafts**. Use the destination menu to change panes or disconnect.
4. **Review and insert.** With a pane selected, press Return in the question or click **Review Draft**. Check the named pane and its current input. Click **Insert Draft** or press Space when that button has focus. Escape on the focused confirmation returns to the question. Moon Rabbit queues a single bracketed paste without Return. Check the CLI, then submit it yourself. For a one-time insertion without pairing, focus the agent and use **Edit > Insert Shared Selection**. Choose the matching draft.
5. **Check a claim.** Select a citation such as `MR7A31BFC0:2-4` and click **Show lines 2–4**. The saved excerpt highlights those lines. The compact check can appear above or below the reply. Scroll the saved text to inspect longer ranges. A bare ID opens the whole excerpt. A line number without the ID stays ordinary text. You can also ⌘-click a reference in either pane or select it and choose **Edit > Reveal Evidence** (⇧⌘R). Escape returns to the pane where you were typing. If you were editing another draft, **Show Draft** reopens that draft. For a reply in another app, use **Find** (⌘F) inside the matching draft and press Return.

**Paste queued** briefly confirms that the local writer accepted the paste. Its disappearance tells you nothing about submission. **Last paste** reopens the exact text queued from this draft, even when the CLI collapses a multiline paste. After editing, **Show current** switches back to the new prompt. Tab from the question reaches the primary action, Copy, Exact prompt and any previous version in order.

**Show Terminal** uncovers the receiving job without discarding your work. **Show Draft** opens the current question, which can belong to another run. A completed citation identifies the evidence for a specific claim. In the compact check, **Prompt** shows the exact prompt, or **Last paste** shows the queued version after edits. **Edit Draft** chooses the cited draft for editing. **Done** and Escape keep your previous draft available.

Ask again to offer another fact. Each new draft has its own reference. Use the draft menu, for example **Draft 2 of 2**, to switch between them. The menu lists short questions or excerpts with their IDs. In a split, open the selection count menu for **Copy Reference**, **Find text or a reference**, **Wrap lines**, **Show in Terminal** or **Close Shared Selection**. Select lines in the saved excerpt to copy a narrower reference. **Copy for Agent** always includes the entire excerpt.

**Show in Terminal** restores the original selection while its screen is current. Output, scrolling, resizing or closing a pane can invalidate that location. The saved text stays available. If there is too little room for the sidebar or you close its terminal window, the reading can open in a separate window.

Press **⌘W** with focus inside the draft to close it and retire its local reference. In the terminal, **⌘W** retains its usual behavior. Closing a draft cannot retract a copy or paste.

**What leaves Moon Rabbit.** The draft uses your optional question and selected output. Moon Rabbit adds a local reference, line numbers and instructions to treat the excerpt as data. Numbering starts at 1 and follows line feeds. The 1 MiB selection limit and plain-text rules above apply. Moon Rabbit adds no surrounding output, paths or titles. The draft stays in memory and out of restoration and activity records.

**What the CLI can do.** A CLI may transform text after receiving it. For example, in a [controlled comparison](shared-context-verification.md#check-what-the-client-submitted) Claude Code converted Unicode line and paragraph separators to ordinary line feeds. Codex preserved them. The receiving CLI keeps its existing conversation history, tools and file permissions. It can run its own commands, consult files or send information to its provider under its own settings. Selecting two lines limits the terminal text Moon Rabbit inserts. It gives the CLI no new access and does not restrict its existing access. The recipient and clipboard can retain what you give them.

Direct insertion requires a focused pane at the live viewport, a foreground process group separate from the launching shell and bracketed paste. Moon Rabbit checks the recipient again at insertion, applies the normal paste safety checks and sends no extra Return. It declines while an earlier write is queued or in progress. The complete paste must fit the 1 MiB input queue, including numbering and delimiters. A job can change after the write, and a running program controls how it interprets input. Verify the destination, especially inside a multiplexer or remote session. A declined insertion never falls back to the clipboard or an ordinary paste.

#### Inspect the commands in a Codex reply

In an unsplit tab, use **Window → Pair with Codex…** to open a new Codex pane. Moon Rabbit looks for `codex` in `~/.local/bin`, `/opt/homebrew/bin` and `/usr/local/bin` in that order. The [live Release trial](shared-context-verification.md#follow-both-commands-in-the-foreground) used version 0.179.0.

Read the folder and permissions on the sheet. The new TUI uses a private local server and your Codex account. It starts in read-only mode. Review and submission check turn identifiers. **Check** can read a whole candidate turn, including other messages and tool output, before confirming a match. A checked paste can be at most 16 KiB with framing. The pairing keeps up to 16 receipts and reads up to 128 KiB of item pages per requested turn. **Disconnect Drafts** ends access. The client keeps running until you close it. Pairing an existing pane for ordinary pastes never enables these reads.

Ask, review, insert and press Return in Codex. For a rerun, edit the question in the same draft. Choose **Check** beside **Last paste** or focus it with **⌥⌘A** and press Space. Use **Next** for the next quoted line, the source menu for a named run or command, and **Done** or Escape to return. For a new question, select part of the command output and use **Ask**. Check **Exact prompt** before sharing. See the [access rules and limits](shared-context.md#check-a-command-result) and [native regression checks](shared-context-verification.md#native-regression-checks).

When a quote shows only status, use ⌘F within the selected command. Press Return on the match to see nearby lines. For a practice run without a model, try [the two offline release decisions](shared-context-handoff.md#can-a-person-catch-the-wrong-region). They use the dedicated test app, a scripted peer and private pasteboards.

See the [design decisions](shared-context.md), [verification log](shared-context-verification.md) and [implementation handoff](shared-context-handoff.md) for ownership, test evidence and next steps.

#### Inspect local activity

**Moon Rabbit > Engine Activity…** shows a snapshot at opening. Recording and Copy totals start paused. Choose **Resume Recording** to enable both. Moon Rabbit remembers the setting and keeps the latest 256 completed events in local preferences across launches. New events replace the oldest. Each event has exactly four fields, in completion order, with elapsed time measured on a monotonic clock and truncated to whole microseconds. The panel shows the count, median and 95th percentile per action in that window of events. Both percentiles use nearest rank. **Copy Events** replaces the system clipboard with the snapshot as tab-separated values, oldest first.

| Action | Meaning of duration and result |
|---|---|
| `copy` | Recheck the live recipient and selection through the pasteboard write attempt. A closed recipient is distinct from a missing or empty selection. |
| `keepVisibleText` | Recheck the target, project the viewport and decide whether to retain it. Excludes window creation and drawing. |
| `keepSelection` | Recheck the target and classify the selected text at dispatch. Excludes window creation and drawing. Leaves the live Copy totals unchanged. |
| `readerFind`, `readerCopy` | Search the kept document and select a match, or attempt to copy its selection. |
| `findNext`, `findPrevious`, `useSelectionForFind` | Dispatch a live Find command from the menu bar, Find Options, Return or Shift-Return. Editing the query is excluded. A dispatch does not establish that a match was found. |
| `exportScrollback` | Capture the bytes before asking for a destination. A capture says nothing about whether a file was saved. |

The recorder reads an existing v1 history and continues its sequence in v2 on the next recorded action. Older builds cannot read v2. Export a snapshot before switching back to an older build. Histories from separate versions are never merged. **Clear Events** clears both versions.

No input, terminal or clipboard text, search terms, paths, hashes, wall-clock timestamps, user or session identifiers enter the log. The app sends no usage data. Action patterns and durations can still reveal activity. Share an export only if comfortable with that information. The report excludes menu validation, logging overhead and time spent reading. It cannot establish user intent, a successful later paste or end-to-end latency.

**Pause Recording** stops new events and Copy totals together. Commands still work. **Clear Events** removes the recent history and restarts ordering without changing the pause setting. **Moon Rabbit > Copy Activity…** separately shows four cumulative live Copy totals. A write counts as accepted when the pasteboard accepts it. A stale target counts under missing selections there. **Reset Counts** clears those four totals. Neither reset clears the other view, normal saved workspace directories or any report already copied to the system clipboard.

For a focused trial, keep a viewport immediately before a redraw. Find and copy the same passage in the reader after the shell advances. Compare outcomes separately from timings. Record the source revision from **About Moon Rabbit** alongside a report when comparing builds. The ring can span revisions, so clear it at the start of a controlled measurement.

**⌘U** uses the Debug host. For a [desktop replay](#full-native-checks), run `MOON_RABBIT_ALLOW_DESKTOP=1 bash scripts/check --release-only` for the optimized app, startup probes and Release tests. The accessibility fixture uses disposable preferences for the same native controls.

### Quality in GitHub Actions

GitHub-hosted runners handle release verification, signing and distribution. [Xcode Cloud](#xcode-cloud-compatibility-builds) checks compatibility with newer SDKs and compilers. The advisory [typing benchmark](#performance-diagnostics) runs on GitHub by default and can use GetMac independently of Quality.

| Trigger | macOS Tahoe | macOS Sequoia |
| --- | --- | --- |
| Pull request | Debug with selected agent smokes, accessibility, Release and selected policy mutations | Checked Release app startup |
| Push to `main` | Release, Debug and accessibility in parallel | Checked Release app startup |
| Manual Quality | Debug with all agent smokes, accessibility and Release | Checked Release app startup |
| Manual preview from `main` | Full app check, all agent smokes and preview packaging | None |

Every trigger also runs the [Moon Prism checks](#moon-prism) on macOS and Linux in parallel with the app jobs. The required `quality` check waits for both platforms.

Quality normally starts Debug, accessibility and Release in parallel on macOS Tahoe. When Mac queues are long, Debug, optimized tests and accessibility can share one runner on pull requests and pushes to `main`. The required `quality` job waits for both app jobs and the full accessibility suite. A preview runs the full app suite inline before packaging.

The two CI phases work together. `bash scripts/check --ci-debug` runs the Debug build and tests, checks coverage against the full source list and can retain the build for CLI tests. `bash scripts/check --ci-release` runs the tooling tests, formatting, lint, policy checks, isolated host compilation and Release checks. The host check uses the Release framework directory and still type-checks all three sets of compilation conditions.

For a [desktop replay](#full-native-checks), prefix the following commands with `MOON_RABBIT_ALLOW_DESKTOP=1`. Both `bash scripts/check --debug-only` and `bash scripts/check --debug-without-accessibility` still include the source and host checks. Run `bash scripts/check --accessibility-only` separately if you used the latter. Run interactive suites one at a time so their windows do not compete for focus.

On a push to `main`, Sequoia startup can begin when Release completes. Debug runs independently and skips the agent smokes already selected on the PR. Debug has 25 minutes, or 65 when it also runs optimized and accessibility tests. Release has 35 minutes to verify the optimized app and its test host. A manual preview has 60 minutes for the combined checks and packaging.

Except for previews, Release uses a test feed URL so startup exercises the Sparkle menu. The Apple-silicon Sequoia job downloads the checked app by artifact ID, compiles the startup fixtures with the runner's toolchain and tests that same app. A missing artifact or skipped Sequoia check blocks Quality.

Debug and Release share [Quality.xcconfig](../Config/Quality.xcconfig). Keep the SwiftPM lockfile in version control. Every enabled lint finding and build warning fails the check. Apply the same rules to app and test code. For a reviewed SwiftLint false positive, scope the exception to `this`, `next`, or `previous` and follow the directive with ` - ` and the reason.

| Automated gate | Requirement |
| --- | --- |
| Compiler and build | Swift 6 isolation, warnings as errors, and a check for warnings in the Xcode log. An independent policy type check enables strict memory safety. |
| SwiftLint limits | Cyclomatic complexity ≤ 5 (including switch cases), function body ≤ 25 lines, closure body ≤ 15, type body ≤ 150, file ≤ 250, parameters ≤ 5 |
| Swift source rules | The syntax checker rejects formatter suppressions, unchecked concurrency, and empty Swift Testing functions. Under `Sources/`, it rejects writable global and type properties. In policy it allows Swift, Foundation, and CoreGraphics imports, rejects class and actor declarations, and flags common reads of the clock, randomness, file contents, and other platform state. |

Read the clock and home directory at the app boundary and pass the values into policy. For example, `Date.timeIntervalSinceReferenceDate` reads the clock, while `date.timeIntervalSinceReferenceDate` converts a supplied date. The source rules inspect syntax, so aliases can hide reads and local names that shadow Foundation APIs can trigger findings.

SwiftLint counts body lengths according to its rule definitions. Coverage uses Xcode’s integer line counts before rounding. The check fails if a source file is missing from the report or the report has no executable lines.

### Moon Prism

Develop the headless library and its tests in [Packages/MoonPrism](../Packages/MoonPrism/README.md). Its [engineering guidance](../Packages/MoonPrism/AGENTS.md) also applies when working from the repository root. The root Swift package exercises application policy. Xcode runs the [command history](../Tests/TerminalCompletedCommandTests.swift) and [anchor](../Tests/TerminalCompletedCommandAnchorTests.swift) regressions against Moon Prism’s public API in Debug and optimized Release.

The [keyboard adapter](../Sources/Prism/PrismViewKey.swift) translates native events into bytes or symbolic keys. The [live session](../Sources/Prism/PrismSession.swift) resolves each key using the engine’s current modes at admission. The [Copy and reading adapter](../Sources/Prism/TerminalSelectionCopy.swift) uses `Reading.capture` with `Int.max` for live Copy and a 1 MiB limit for readings captured by `TerminalSession`. The reader owns the accepted string independently of the live session. AppKit chooses the responder and owns the pasteboard operation.

The [startup factory](../Sources/Prism/StartupSession.swift) always creates a Prism session. Session fixtures, native UI audits, real agent runs and live terminal checks all exercise Moon Prism. The source checker rejects SwiftTerm imports across app and test targets.

[The linkage check](../scripts/check-prism-linkage) requires Moon Prism in the Debug, Accessibility and Release hosts and rejects both the legacy adapter and static or dynamic SwiftTerm linkage. [Optimized startup](../scripts/quality/ReleaseStartupProbe.m) also verifies the first responder after the child sets the terminal title.

Run `make test-moon-prism` with Swift 6 and Python 3.10+ on macOS or Linux. This check copies the package to a temporary directory without build products, checks the evaluated manifest before dependency resolution, builds it and runs Swift Testing in Debug and optimized Release. It compares SwiftPM’s target file lists with the Swift files under `Sources/` and `Tests/`. This catches a test file omitted from both builds and a library file placed outside coverage. Both runs must exercise the same nonempty set of tests. SwiftPM's Debug coverage is evaluated against all engine sources separately from application coverage. The same thresholds and integer comparisons apply. For a Swift-only checkout, use the [standalone commands](../Packages/MoonPrism/README.md#run-independently).

`make check` includes this check. Quality runs it in a required matrix on `macos-26` and `ubuntu-24.04`. The existing Mac source checks also format and lint the package manifest, sources and tests. They inspect imports even inside conditional compilation. Engine sources use the Swift standard library, tests can also import MoonPrism and Testing, and the manifest can import PackageDescription. The shared mutation and platform observation checks apply to engine sources while allowing a screen to own its state.

#### Live Moon Prism sessions

Run the **MoonRabbit** scheme normally or open the checked Release app. No preference, environment setting or alternate build is needed. Each new pane gets its own session. A running process keeps its original session until it exits.

Each pane has one Moon Prism continuation and one native AppKit text view. [TerminalProcess](../Sources/PTY/TerminalProcess.swift) starts and reaps the child and supplies the PTY. Its private serial queue observes the foreground job and advances Moon Prism in steps of at most 64 KiB. A session lock orders each step with input, scrolling and resize. A successful PTY resize and its matching grid change share a turn. The session admits replies during the step, then releases the lock before submitting writes. Transport completions can advance the writer without a main-actor turn. The [controlled child tests](../Tests/PrismProgressTests.swift) check the actual answers while drawing is stalled.

The main actor takes a snapshot of the latest state when it draws. Only one redraw request needs to be pending. Find, reading and link hit tests use the displayed snapshot. A paste rechecks the live bracketed-paste mode at admission. Input and replies share a 1 MiB ordered writer. Excess submissions are rejected whole with a beep. A failed write stops the writer because a prefix may already have reached the child. A reply never acknowledges a result badge or cancels pending user input.

The session queues host effects in order. Moon Prism preserves every bell. Moon Rabbit sounds once for a run of consecutive bells, even across reads. A different output byte or admitted user input starts a new run. A BEL that terminates an OSC command makes no sound. A title or OSC 7501 status retains the foreground job sampled when that control sequence finished, even when the sample is unknown. Keeping each title matters because an intermediate title can clear or reopen a Needs Input episode. A clipboard request also retains its original process watch for the consent check. A sample cannot establish authorship of every buffered byte. Printed text uses no queue space.

The queue charges at least 64 bytes per record against a 1 MiB budget. Each of up to 64 storage batches holds up to 256 records, 64 KiB of charged cost and one distinct clipboard watch. The charge is released when the batch drains. Only the producer waits for space and it holds no session lock while waiting. The main actor delivers up to 16 records per turn so input, drawing and notifications can make progress during a burst. Closing discards pending records, wakes a waiting producer and cancels pending writes.

The pane applies each title immediately. Its [window controller](../Sources/TerminalWindowPresentation.swift) schedules at most one native title update and reads the current active pane when it runs. Focus changes, exit and Rename Tab use the current title synchronously. The [pane picker](../Sources/TerminalPanePicker.swift) filters and ranks every change because a temporary loss of a match must clear selection. It can update visible labels in place when only titles changed and the same panes remain in the same order. Offscreen rows use the latest values when they appear.

A process exit source reaps the child independently of the main actor. Reaping and signaling share one lock, so a delayed kill cannot target a reused PID. Closing stops the active write channel before sending SIGTERM once. It escalates after 500 ms if the same child is still running. The output queue finishes its current read and drains available bytes for up to 500 ms from reaping. A descendant holding the terminal open cannot extend that deadline. The [process tests](../Tests/PrismProcessTests.swift) hold a read across exit. [Boundary tests](../Tests/PrismBoundaryTests.swift) verify that the drain consumes a pending byte and stops at an idle descriptor, and that a stalled paste stops at closure. Bytes already buffered in the kernel can still reach the child.

Natural exit waits for admitted records and publishes the final page before the exit event. A sustained stall can still exhaust the PTY’s finite drain, particularly with many host effects. The transport reports expiry separately from the child status. The shell title then says “Final output may be incomplete” because a timeout alone cannot prove loss. The transcript contains only terminal content.

Try typing in each side of a split, resizing a wrapped line, scrolling into earlier output and returning to live text. The [native tests](../Tests/PrismSessionTests.swift) use the startup factory and controlled children. [Interactive zsh](../Tests/PrismInputTests.swift), [Vim](../Tests/PrismSessionTests.swift), [split routing](../Tests/PrismSessionTests.swift) and [output during a busy window](../Tests/PrismDeliveryTests.swift) cover different failure modes.

Moon Prism supports a [subset of terminal instructions](../Packages/MoonPrism/README.md#live-sessions). Find searches the active page and its history. A [selection across scrollback](../Sources/Prism/PrismHistorySelection.swift) stores each range as two physical row positions in the presented page. TextKit highlights the visible portion. Copy, Services and accessibility read the full range. The [edge tests](../Tests/PrismEdgeSelectionTests.swift) drive one row per tick and also exercise the tracking run loop with no further drag events. Copy and Find mask concealed glyphs. The host checks the recipient before delayed input, prompts before ordinary multiline paste and asks before sharing clipboard text with a program.

[Resize](../Sources/Prism/PrismResize.swift) checks the displayed selection against pending output, then changes the grid and snapshots its new coordinates under the same intake lock. [Engine tests](../Packages/MoonPrism/Tests/MoonPrismTests/LiveSelectionBoundaryTests.swift) exercise every scalar-aligned span of a Unicode sample across repeated size changes. [Hidden tests](../Tests/PrismSelectionResizeTests.swift) check the selected occurrence as well as the bytes, including when an identical line remains visible. A selection can survive while a prior action based on it expires.

[Mouse reporting](../Packages/MoonPrism/Sources/MoonPrism/LiveMouse.swift) uses legacy bytes or SGR coordinates (1006). At live output, X10 mode 9 reports only button presses. Modes 1000, 1002 and 1003 report presses and releases. Mode 1002 adds drag, and mode 1003 also reports motion without a button. Shift and Option preserve local left-button selection. The [recording child](../Tests/PrismMouseTests.swift) checks the bytes delivered to the active pane.

A wheel event sends button 64 or 65 presses in modes 1000, 1002 and 1003 at live output. Shift keeps that event local. Moon Rabbit supplies each vertical delta and row height in units of 1/65,536 of a point for precise events or 1/65,536 of a line for other wheels. [Moon Prism accumulates the signed distance](../Packages/MoonPrism/README.md#replay-fractional-movement-and-momentum) and uses the current terminal state when a row completes. A new touch starts a fresh row even when the same event ends the previous momentum.

Partial movement leaves Find, the displayed frame and the input revision unchanged. If the writer refuses a report, the session sounds a warning and preserves any pending Find. Only the remaining fraction carries forward. The [input tests](../Tests/TerminalCommandInputTests.swift) verify focus reports and OSC 133 prompt clicks with a recording child. Mode 1004 reports changes of keyboard focus without acknowledging a pending result. Only a shell that requests prompt clicks gets input from an unmodified click in its editable line. Graphics remain unsupported. [Changing the system appearance](../Tests/TerminalChromeTests.swift) recolors the existing view without writing to the child. A DECRQM query for appearance reporting mode 2031 returns 0 (unrecognized).

[Moon Prism](../Packages/MoonPrism/Sources/MoonPrism/LiveCommandHistory.swift) keeps OSC 133 prompt, output and completion markers with their grid rows. Markers move with reflow and disappear when the corresponding rows leave history. [The session](../Sources/Prism/PrismHistory.swift) navigates the focused pane’s retained prompts and failures. Selection requires a complete, line-aligned output range, including commands spanning multiple screens. [Engine tests](../Packages/MoonPrism/Tests/MoonPrismTests/LiveCommandHistoryTests.swift) cover marker parsing and retention. [App tests](../Tests/TerminalHistoryTests.swift) check the View menu, shortcuts and focus across panes. Run `make test-hosted-accessibility` for the [command replays](../Tests/TerminalCompletedCommandTests.swift), including one-byte delivery, and the hidden menu and input checks.

Command-click checks the displayed glyph and the complete visible token across soft wraps. OSC 8 targets stay attached to printed cells. Only HTTP and HTTPS destinations are eligible. If the target differs from the visible address, the user must confirm the destination and the session rechecks it before opening. Hidden metadata cannot request a local file.

#### Advance a child without acknowledging a result

In the [full reset test](../Tests/PrismReportTests.swift), a shell reports a completed task and a blocked child. The tab shows **Needs Input**, which takes priority over **Result Ready**. Pressing Return to advance the shell would [acknowledge the result](../Sources/Prism/PrismActions.swift) before the reset. The visible badge could stay the same while the test loses one of the conditions it needs to check.

1. Disable echo in the fixture with `/bin/stty -echo`. Pause with `IFS= read -r line` after the initial reports and again after the operation under test.
2. On the main actor, save the result episode. Use `try #require(session.writer.enqueue([13]) == true)` to send a carriage return directly through the PTY writer. Check that the same episode is still present before yielding the main actor.
3. A successful enqueue means the writer accepted the byte. Have the child print a distinct marker after the operation so the test can verify that it ran. While the child is still paused, check the attention records and the tab badge before allowing another report or exit.

Use this technique only for fixture synchronization. To test keyboard routing or acknowledgement itself, send the key through the native view. To check the fixture, substitute `session.send([13])` for the first direct write. The episode check should fail immediately.

### Xcode Cloud compatibility builds

Use Xcode Cloud to catch SDK and compiler changes ahead of the pinned GitHub build. Its results are advisory. Keep the GitHub Quality run for the exact commit on `main` that the signed build verifies.

1. Open `MoonRabbit.xcodeproj` in Xcode 27 or later and sign in with an Apple Account on the developer team. Open the Report navigator (⌘9) and select **Cloud**. The [shared manifest](../MoonRabbit.xcodeproj/xcshareddata/xcodecloud/manifest.json) identifies the existing MoonRabbit product. See [Apple’s setup guide](https://developer.apple.com/documentation/xcode/getting-started-with-xcode-cloud) for a new product.
2. **macOS Compatibility** builds `main` daily at 3:17 AM Central and checks pull requests targeting `main` when Swift, project, scheme, xcconfig, shell or dependency setup files change. New pushes cancel superseded PR builds. The workflow has one macOS **Build** action using the shared `MoonRabbitCompatibility` scheme and **Latest Release** for Xcode and macOS. Xcode uses the local Moon Prism package and the committed `Package.resolved` for remote dependencies. Leave distribution and release credentials out of this workflow.
3. **macOS Accessibility** runs a separate macOS **Test** action with `MoonRabbitAccessibility`. Compare its results with the test plan from GitHub Quality. GitHub Quality still verifies each expected test ran and passed. A standard Test action on `MoonRabbit` does not reproduce the fresh test hosts, coverage merge or agent smokes.
4. Edit [start conditions](https://developer.apple.com/documentation/xcode/configuring-start-conditions) in **Integrate > Manage Workflows**. The manifest identifies the product. Apple stores the triggers. Check [compute usage](https://developer.apple.com/xcode-cloud/get-started/) in App Store Connect. The included 25 hours cover 1,500 task-minutes per month across the team. Count parallel actions separately.

### Policy mutation testing

Run `make test-policy-mutations` locally or run **Policy mutation** in GitHub Actions. Quality requires the mutation check on pull requests that change the policy sources, policy tests, or the mutation check itself. The standalone workflow runs every Monday on `main` and on demand. On GitHub’s `macos-26` runner, the mutation job prefers Xcode 26.6 and falls back to the selected toolchain if that path is missing. It accepts only Xcode 26.6 (17F113) or 27.2 (27B52). The check mutates `Sources/Policy/` and runs the standalone Swift Testing suite. Results, mutant diffs, and test logs are saved under `.build/policy-mutation.*/`.

The check fails when a new mutation survives or has no coverage, when a verdict has an integrity warning, or when the runner produces no valid score report. For a behavioral survivor, add the smallest deterministic test that demonstrates the broken contract. When a survivor is equivalent, record the reason in the review for any change to the [baseline](../Config/PolicyMutationBaseline.json). Remove an exemption when its mutation is caught or removed. Restore coverage if a previously covered mutation becomes uncovered. If an uncovered mutation is now reached and survives, review its behavior before recording the new verdict. [Runner verdicts and baseline behavior](https://github.com/ericodx/swift-mutation-testing/blob/v1.7.1/Docs/USAGE.MD#quality-gate)

### Prioritizing coverage cleanup

For an AppKit or session cleanup, start with the merged `coverage.json` from a successful [full Debug run](#full-native-checks) at the revision being reviewed. Score a source declaration as `C + C² × (1 − f)³`, where `C` is cyclomatic complexity starting at one and `f` is its executable-line coverage fraction. Confirm the declaration and its uncovered lines in Xcode before acting. Generated functions and ambiguous coverage matches can skew a ranking. Inspect the behavior behind a high score and prioritize tests that establish an observable result. [CRAP formula](https://www.artima.com/weblogs/viewpost.jsp?thread=210575)

For example, [session cleanup](../Sources/Prism/PrismSession.swift) has different effects before launch, while the child runs and after exit. A controlled child can establish whether a second close attempts another termination and whether the final exit reaches the owner.

### Delayed terminal input

Moon Rabbit’s ordered writer submits accepted text before the next keystroke, including an immediate Return. This covers text pasted through the menu and paths inserted by a direct file drop. A paste that needs confirmation joins the queue when approved. A pending confirmation or file promise reserves no place in the input stream.

Paste confirmations, OSC 52 clipboard reads, the file picker and promised files share a watch while they wait in a pane. Moon Rabbit compares the shell PID, shell process group, and foreground process group at delivery. A macOS `kqueue` watch also records `exec` and exit for the shell or foreground group leader, including replacement by the same executable. If the leader can't be watched, for example after it exits early in a pipeline, the delayed operation is declined.

Accepted keyboard input, ordinary paste and **Edit > Insert File Paths…** invalidate pending deliveries synchronously. Return can change the reader without changing the shell PID. Terminal replies do not acknowledge a result or revoke user input. Separate drops can finish independently. Each drag waits for all its file promises, skips failed items and inserts the remaining paths in drag order.

This check can't identify every reader within a process group, changes inside SSH or a multiplexer, or a shell changing commands without an input event. A process can also change before watch registration or between the final check and the PTY write.

### Starting in the requested folder

[TerminalLaunch](../Sources/PTY/TerminalLaunch.swift) opens the PTY and reserves the write descriptor before forking. A failed allocation cannot run a shell startup file. The child attaches the slave as its controlling terminal with `login_tty` and closes unrelated descriptors. The [private server](../Sources/Prism/ServerProcess.swift) uses the same launcher with a separate PTY.

The child initially shares the app’s working directory. The [child launch code](../Sources/PTY/TerminalSpawn.c) reports the result of `chdir` through a separate close-on-exec pipe. It also reports an `execve` failure on that pipe. Until it succeeds, use the requested folder for the title, workspace and new panes or tabs. Only read the live folder of a confirmed child. Without a directory report, relative file links require a live reading.

An explicit folder request must succeed. Restored and inherited folders can fall back once to the default launch plan's home directory. If neither directory works or the executable cannot start, Moon Rabbit reports a launch failure. A shell that runs and exits with status 127 still gets a normal exit title.

An attention event or exit can arrive before the first title poll. Resolve the launch folder before publishing the pane’s status so a background alert identifies the folder the child entered.

After the first live reading, a failed lookup preserves the last known folder for restoration. A new shell uses the default plan when its source has exited or its live folder is no longer available. Test this during output drain, when the process can still report `running` after the shell has been reaped.

### Closing live sessions

Close and quit sample the local foreground job and the stopped process groups among the shell's direct children. A suspended job can resume with `fg`, so even a responsive prompt can require confirmation. A background helper alone doesn't require one. An active Needs Input indicator still protects the pane. A working report can outlive its command and is insufficient by itself.

The parent can return from `fork` before the initial `exec` finishes. For login sessions, Moon Rabbit checks the executable path and starts watching for replacements once it observes output with the shell or a startup program running. Each approval also watches the observed foreground leaders until the decision completes, including a deferred quit. Ordinary typing leaves the decision valid. Recheck after the old sheet detaches so a new sheet can appear in the same window.

These observations have limits. A same-image replacement before the watch starts, a reader inside a job group or remote session, and a change after the last sample can escape detection. If a pipeline loses its leader, confirmation can still use the observed groups. An incomplete child list or unknown foreground on a live terminal prompts conservatively.

### Accessibility checks

Run `make lint` while editing to check formatting, SwiftLint, Swift source rules, and independent policy compilation without building the app. `make check` runs those checks and compiles affected UI tests. GitHub Quality runs the required accessibility audits.

Run `make test-hosted-accessibility` to work on accessibility while using the Mac. This builds a separate Debug agent in `.build/HostedAccessibility`. Before discovery, it checks the background-only flag and the checkout-specific bundle identifier. It also checks the generated Xcode test configuration for the expected host, test bundle and `MOON_RABBIT_TEST_HOST=1`. The last setting keeps the app from starting a normal terminal session. It runs `TerminalHostedAccessibilityTests` plus [individually reviewed methods](../scripts/optimized_tests.py) from `TerminalWindowTests`. Each batch has to record a pass for every selected method. For exports, discovery must include all six methods and the result must show all ten cases passing exactly once. A passing method can conceal a missing argument. Keep the rest of `TerminalWindowTests` out of this command because many fixtures show a window.

The [kept-text fixture](../Tests/TerminalReadingWindowTests.swift) borrows the real reader window without presenting it. It checks focus, copy, scrolling, Find and announcement requests. The same local run covers Moon Prism view input, drawing, composition, selection and search. Add methods from the mixed suite only after checking every helper for window presentation, app activation, shared pasteboards and global input.

[Redraw tests](../Tests/TerminalRedrawAccessibilityTests.swift) launch a fixture shell in a [hidden Moon Prism terminal](../Tests/Support/HostedPrism.swift). Check the visible text, accessible cell coordinates and the shell’s reply after typing through the host.

[The terminal tests](../Tests/TerminalHostedKeyboardTests.swift) deliver local keys to Moon Prism and check replies from real shells, Find selection and dismissal, Return to Live, and copying a space or an unprinted cell at the margin. [The picker tests](../Tests/TerminalHostedPickerTests.swift) compare native and accessible rows and selections, then check the revealed pane ID or cancellation.

[The export tests](../Tests/TerminalHostedExportTests.swift) verify that Export Scrollback is disabled for the hidden window, then enter at the same snapshot operation used by the menu. [HostedExports](../Tests/Support/HostedExports.swift) keeps destination, write and recovery callbacks in separate `ReplyQueue` instances. A destination reply only starts the write. Wait for the serial writer's real result, check the file bytes and any untouched files, then deliver the result and check the deferred quit reply. Build expected bytes from the shell script. Comparing two calls to the exporter could hide a shared error. Keep the installed shortcut, save panel, recovery sheet and actual app termination in their foreground tests.

[PreparedWindow](https://github.com/jtlopezdev/appkit-testing-library/blob/341e3fe0c3e1116fec82cb14cae5586c2c9e78bc/Sources/AppKitTesting/PreparedWindow.swift) borrows a hidden window that the fixture owns. Close its host with `defer { prepared.host.close() }`. For keyboard checks, create the window with `defer: false` and give each shortcut a unique binding. Use explicit local targets except for the focused field’s Select All check.

[HostedCommandWindow](../Tests/Support/HostedCommandWindow.swift) builds the production menu without installing it. It gives the delegate one hidden terminal window, local window selection and private pasteboards. Use `try app.command("Clear Scrollback", in: "Edit")` to inspect the explicit target’s validation result, then call `try command.activate { … }` once and check the effect on the pane. Query again after any change. This also works for items without shortcuts. It skips whole-menu updates, responder-chain lookup and menu tracking. For a stale-action test, send the original selector directly to its verified local target so the handler still has to reject it.

Use the prepared window’s shortcut checks when the key binding matters. Keep installed menus, native tab selection, sheets and application-wide keyboard routing in the foreground suite. Use injected drivers for secure keyboard entry, Dock attention and notification delivery.

[Menu checks](../Tests/TerminalHostedCommands.swift) start at the detached production menu root with explicit targets and controlled window selection. A fresh split window gets its own Command-F offer. It must decline without opening Find, changing the private Find pasteboard, moving focus or changing the observed output. Keep the menu offer in a separate fixture. Submit a fresh line to the focused shell and compare its full reply. With echo off, a buffered byte can be invisible until Return.

Verify the actual field, pane and shell replies even when AppKit reports success. For Find, check native and accessible UTF-16 offsets through three identical hits and wraparound. Two hits cannot distinguish Next from Previous. For Select All, keep the detached Edit menu alive, verify its implicit Command-A binding against the focused Find editor, and check the selected text before and after Return. Keep Select All and Copy on the desktop for responder routing.

[Reader checks](../Tests/TerminalHostedReaderTests.swift) test the Wrap shortcut and a private pasteboard. [Wrap while editing Find](../Tests/TerminalReadingWrapTests.swift) also compares the original editor and its selection before and after the shortcut. Sampling can detect an intervening range or affinity change. Equal samples cannot prove continuity.

[Panel checks](../Tests/TerminalHostedPanelsTests.swift) inspect response order, button configuration, exported data and the exact dismissal request. For the long path, measure both viewport edges in a nondeferred hidden window. A read-only text view can scroll without moving its selection. Keep the presented sheet for initial focus, keyboard cancellation, window layout and Apple's audit.

[Alert checks](../Tests/TerminalHostedAlertTests.swift) capture the alert at the presentation call. Check the owner, button order, default, destructive state and requested Escape response, then answer once. Verify the resulting counts, private pasteboard and shell input. The visible tests still cover the actual presentation, keyboard dismissal, window activation and accessibility audits.

Use [pasteboard snapshots](../Tests/Support/HostedPasteboardState.swift) only for private boards with locally supplied data. A successful string write can leave `changeCount` unchanged. Compare the items, types and bytes as well as the count before concluding that a shortcut or edit left the contents alone.

The Moon Prism terminal is a read-only text view that accepts keystrokes. Set the initial responder through its window, then type through the original element. The shell fixture checks the active pane and samples a focus watch from the window’s responder callback while delivering the command and Return. Sample before and after the controller’s original callback. It can restore focus before returning. Verify the child’s replies as well. Setting focus again after a split, dismissal or close would hide a routing failure. The foreground tests still exercise menu shortcuts, cross-window focus, sheets and Apple’s audits. Run them separately when the keyboard and pointer are free. Two concurrent accessibility runners can send input to each other’s windows.

For isolated controls, `MoonRabbitTests` pins [AppKit Testing Library at 341e3fe](https://github.com/jtlopezdev/appkit-testing-library/tree/341e3fe0c3e1116fec82cb14cae5586c2c9e78bc#use-it-in-a-project). Mount a detached view in an `AppKitHost` on the main actor and close it with `defer { host.close() }`. The host uses a hidden window and needs a Mac windowing session. Before replacing an assertion, [compare both tests](https://github.com/jtlopezdev/appkit-testing-library/blob/341e3fe0c3e1116fec82cb14cae5586c2c9e78bc/Migration.md) in a disposable copy. Run the same methods on working code, with one deliberate defect, and again after restoring the code. Check that both versions fail at the intended assertion.

The [pane picker test](../Tests/TerminalPanePickerLayoutTests.swift) compares available and intrinsic widths in label points, then checks fit, clipping and overlap after each resize. The long title and folder path should compress horizontally but retain their full line height. The pane position, status and availability should fit. A transparent label can pass `fitsWithoutClipping`, so keep the rendering checks.

Exercise [picker dismissal](../Tests/TerminalPanePickerTests.swift) through the running app. Check the destination and focus before inspecting the hidden panel. [`expectDismissed`](../Tests/Support/PanePickerControls.swift) verifies that the controller closed and borrows the panel to check that both AppKit and accessibility report zero rows and no selection. Calling `dismiss()` first would hide a broken dismissal.

The [badge tests](../Tests/TerminalTabBadgeTests.swift) check the exposed image name on creation and after updates, alongside the native 1× and 2× pixel checks.

The [pane tests](../Tests/TerminalFindRecoveryTests.swift) check the size AppKit accepts with the 124 × 52 minimum active. Keep the detached tests too. They impose smaller frames and verify the actual size before checking how much space the terminal receives.

The [Find component test](../Tests/TerminalFindRecoveryTests.swift) checks the original field’s focus and UTF-16 selection after repeated feedback. Read the hosted window’s messages first, then check the recorder’s total request count. This includes any requests triggered by window getters during host validation. An extra request to another window leaves the filtered messages unchanged. Redirecting the only request leaves the total unchanged. Closing the host must leave the count unchanged too. The [keyboard test](../UITests/TerminalKeyboardAuditTests.swift) sends ⌘F and Escape through the app, checks the private Find pasteboard and verifies the input received by both shells.

For [Find](../Tests/TerminalFindTests.swift), [quit feedback](../Tests/TerminalQuitRecoveryTests.swift) and [picker announcements](../Tests/TerminalAttentionDisplayTests.swift), check requests while the real windows are visible. [`expectMessages`](../Tests/Support/AnnouncementRecorder.swift) takes a snapshot for the intended window, compares the messages in order and checks for zero requests to other windows. Repeat the check after nested updates and dismissal. The [picker failure test](../Tests/TerminalPanePickerAccessibilityTests.swift) also records how many requests preceded each reveal attempt. The recorder observes callback requests. Use VoiceOver to check speech.

Keep visible integration tests for application shortcuts, menus, sheets, key-window changes and terminal sessions. A hidden host cannot verify routing through the running app or replace a rendered contrast check.

The accessibility check runs the `MoonRabbitAccessibility` XCUITest scheme. App launch, split panes, Find feedback, and a tab with a Needs Input badge must pass Apple's macOS accessibility audit. Every selected test must record a pass. The result bundle is saved as `.build/check.*/Tests-Accessibility.xcresult`. For one affected audit, [preview the desktop plan](#when-a-test-needs-the-desktop). For a deliberate replay of all audits, use `MOON_RABBIT_ALLOW_DESKTOP=1 bash scripts/check --accessibility-only`. [Apple's audit guide](https://developer.apple.com/documentation/accessibility/performing-accessibility-audits-for-your-app)

XCTest flagged high-contrast `NSAlert` text on macOS 26.5.1 in Xcode Cloud and in a standalone app on macOS 27.3. For each version, [the sheet audit](../UITests/TerminalAccessibilityFixture.swift) checks the rendered pixels of specific reported labels. The expected text must match exactly one label inside the foreground sheet at the reported frame. Other versions use the standard audit. The 26.5.1 Copy Activity report has a wider paragraph gap, so its check requires the measured positions, heights and word counts of all eight lines.

The Codex sheet uses a fixed project name containing spaces in the UI runner’s temporary folder. A random UUID can have a word-sized gap between two glyphs. Create the folder exclusively and fail if it already exists. The [Codex audit](../UITests/TerminalCodexAuditTests.swift) verifies the full folder name and the wrapped text. It also tests ⌘F inside a checked command, a miss, both Find arrows, a successful Return, and the next quoted source. Keep the feedback and query visible when the field editor resigns for the full hierarchy audit.

Both test targets compile the same [contrast measurement](../UITests/SheetTextContrast.swift). The [synthetic bitmap tests](../Tests/SheetTextContrastTests.swift) run with Swift Testing in MoonRabbitTests. The UI audits supply screenshots from the running app.

The check estimates the background from the top and bottom margins and includes matching interior pixels in the least favorable contrast calculation. It rejects unexplained line gaps, checks the Copy totals separately from the wrapped introduction and estimates the word count from spacing relative to letter height. In each detected run of ink separated by blank columns, at least a third of the ink pixels must reach 4.5:1. This allows softened edges on these uniformly styled labels. The spacing estimate depends on the stock alert typography. Missing or ambiguous samples leave the audit failure in place. Inspect the screenshots and measured ratios in the test result.

Quality builds the accessibility app and UI test runner on each Mac. Xcode enumerates the tests in the built suite, so a new UI test joins CI automatically. Disabled tests and empty or duplicate discoveries fail the build. When Mac capacity is limited, one worker runs all the UI tests. For parallel runs, the first Mac shares only a JSON plan of group numbers and test identifiers. Each worker checks the app’s revision against the workflow commit and compares its entire plan with the first Mac’s plan before running its own group with `test-without-building`. Every assigned test must pass exactly once. The job summary lists individual times.

[The scheduler](../scripts/partition_accessibility.py) assigns the longest estimated tests first to the least loaded group. It targets three minutes of tests per Mac and uses up to four Macs. New cases start at 12 seconds. Update estimates from the timing summaries as workloads change. Discovery also invokes the Xcode test runner. To reproduce a group on a free desktop, run `MOON_RABBIT_ALLOW_DESKTOP=1 bash scripts/check --accessibility-build`, then `MOON_RABBIT_ALLOW_DESKTOP=1 bash scripts/check --accessibility-group DIR 1` with the printed directory and group number. Keep the same commit, Xcode build and architecture.

UI workers require Apple silicon and Xcode 26.6 (17F113).

The Find test checks the search field's accessible name and value while typing. It audits names and the hierarchy with feedback still visible after the native field editor resigns. On macOS 26, the suite recognizes two AppKit findings by role and context. The hierarchy audit can flag an unnamed group inside the green full-screen button. The audit visits every window, including the terminal behind a reader, so the check uses the actual system button frames from all windows. The description audit can flag the empty system Touch Bar. The audits still report findings on app controls.

| WCAG 2.2 criterion | Blocking check |
| --- | --- |
| 1.4.1 Use of Color | Every theme uses a crescent beside Ask, a rabbit-eared question bubble for Needs Input and an open envelope for Result Ready. Tests check the 14-point template pixels at 1× and 2×, accessible names, and tint changes through the Theme menu. The Needs Input badge names the waiting pane or both panes in a split. |
| 1.4.3 Contrast (Minimum) | Resolved default themes retain their 7:1 text requirement. [Terminal samples](../Tests/TerminalRenderedContrastTests.swift) must reach 4.5:1 in rendered pixels and AppKit text attributes. Tests exercise ANSI, indexed, truecolor, dim, inverse, default and selected text in every theme and appearance in Debug and optimized Release builds. |
| 1.4.4 Resize Text | Keyboard zoom reaches 200% and resizes the running shell. |
| 1.4.11 Non-text Contrast | Theme badges and the rendered line cursor must reach 3:1 against the theme background. Selection and the split focus edge must reach 3:1 against the pane background. [Split tests](../Tests/TerminalSplitContrastTests.swift) exercise program-selected cell colors, high contrast appearances and a divider whose background rounds at the threshold. |
| 2.1.1 Keyboard, 2.1.2 No Keyboard Trap, 2.4.3 Focus Order, and 2.4.7 Focus Visible | Native actions exercise tab activation, pane focus, Find dismissal, and split pane closure. Tests query AppKit for the resulting accessible focus and check the position of the split focus indicator. For ⌘⇧U, a fixture shell verifies input after leaving Find or the About panel. Tests also change focus between menu validation and dispatch. |
| 4.1.2 Name, Role, Value | The source checker rejects blank literal accessibility names. Tests verify AppKit names and roles, terminal text ranges, and focused elements. |
| 4.1.3 Status Messages | The source checker rejects statically invalid announcement payloads. Find tests require announcements for invalid regular expressions and searches with no matches. Split tests verify the subtitle, tab badge tooltip and accessible name as the waiting pane changes, including during typing. |

The tab test renders the same attributed title over every theme background in both appearances at 25% foreground opacity to simulate dimming. At least 5% of the fixed glyph sample must reach 4.5:1. The test also checks that AppKit still chooses the font and foreground. Program colors apply to grid cells. OSC 11 and OSC 111 leave the theme background unchanged. When changing window chrome, also sample the rendered title and both selected and unselected tabs on macOS. Measure with the terminal key, then with another ordinary window key and main. Check the initial background, inverse video and a program-selected RGB cell background before and after a theme change. Repeat in both appearances with Increase Contrast off and on. Record the effective setting and restore its original value.

The Quality workflow publishes an ANSI contrast table for all 256 indexed foreground colors in each theme and appearance. The same table is saved as `.build/check.*/ansi-contrast.md`. It records which palette colors need renderer adjustment against each default background. [WCAG guidance for non-web software](https://www.w3.org/TR/wcag2ict-22/)

Changes to screen-reader navigation or announcements need the [VoiceOver evaluation](voiceover-evaluation.md). Changes to Braille output, Voice Control, or Switch Control also need a run with the affected assistive technology. Record the macOS version, task, and observed behavior in the review. [Apple’s accessibility testing guide](https://developer.apple.com/documentation/accessibility/performing-accessibility-testing-for-your-app)

## Shell environment and program status

For login shells, Moon Rabbit sets `SHELL` to the validated account shell path or the `/bin/zsh` fallback. It preserves the configured path through symlinks and ignores the parent’s `SHELL`. Startup files can change the value. Explicit command launches only get `SHELL` if their launch plan supplies it.

New shells inherit the app’s SSH agent socket (`SSH_AUTH_SOCK`) and locale settings (`LANG` and `LC_*`). Moon Rabbit defaults `LANG` to `en_US.UTF-8` when it’s empty or unset, and supplies `TERM` and `COLORTERM`.

Tools can report when they’re waiting for input or have finished a task using OSC 7501. [Program Status Protocol](https://www.superlogical.com/rex/docs/build/program-status)

### Terminal notifications

Terminal programs can send alerts with OSC 9, OSC 777, or Kitty OSC 99. These alerts use the same permission and appear when their pane is out of view. OSC 99 supports title and body text in plain UTF-8 or the independently decodable Base64 chunks sent by `kitten notify`, with up to 2,048 total text bytes per message. To try a terminal alert, run a command below and switch to another pane, tab, or app before it finishes.

```sh
sleep 3; printf '\033]9;Build complete\007'
sleep 3; printf '\033]777;notify;Build;All tests passed\007'
sleep 3; printf '\033]99;;All tests passed\033\\'
```

Each pane can have up to eight complete terminal messages waiting for the main queue and eight more awaiting a permission check or submission to macOS. A full stage drops incoming messages until space opens. Repeated messages remain distinct. **Needs Input** and **Result Ready** alerts are independent of these limits.

Moon Rabbit checks pane visibility when the main queue handles each message. Viewing the pane invalidates requests still awaiting authorization or posting. They keep their slots until the system calls finish. Previously delivered alerts remain in Notification Center.

## Agent smoke tests

These tests open windows and use the desktop. For a deliberate local run, prefix each smoke command below with `MOON_RABBIT_ALLOW_DESKTOP=1`. Prefer the Quality workflow.

In GitHub Actions, choose **Quality > Run workflow** to run the pinned agent smoke tests on demand. The workflow also exercises all three clients on pull requests that change application or Moon Prism sources, shell integration, build settings, or the smoke fixtures and harness. The tests share the Debug job's build. For a preview, one runner performs the full check and packages the verified app and symbols after the smokes pass.

New commits cancel the previous run for the same pull request. The Debug job summary shows first-party coverage when the coverage check passes. Failed jobs keep available logs and test result bundles for seven days.

The paired Claude and Codex journeys use [the same two-run scenario](../Tests/Support/SharingRerun.swift) in a 720 × 482 point window. A test-only writer checks the actual submissions during review. It allows complete cursor-position replies during resize and requires one framed paste exactly matching the preview. A separate Return submits the question. While the service holds its reply, the human finishes a private command, runs a second version, edits A's question and leaves B's new draft local. Both loopback services reject duplicates, surrounding output, private input and later-run text. Both supply the observations, citations and follow-up. These tests measure transport and navigation. They cannot measure model accuracy.

After Escape, [the clarification test](../Tests/Support/AgentClarification.swift) types `timeout 12s` in the CLI. Both clients must show those 11 bytes in the composer before a separate Return. The loopback fixtures verify that the new text answers a request about A, keep checking all blocks for private markers and distinguish the new fact from the saved lines. A second Check must still open `retry later` in A, with B unsent. Codex’s transcript checks run on the first answer, before more output moves its link away.

To repeat the paired checks with a selection from a kept reading, run `TEST_RUNNER_MOON_RABBIT_KEEP_EVIDENCE=1 make test-codex test-claude` with the same binaries. The test leaves a different private selection active in the live pane and closes the reader before review. On Codex it also compares Control-T, Page Up, Keep Visible Text and Control-T again with scrolling the client transcript by wheel. Both paths must return to the question in the latest response. Check the captured line and the exact keyboard input while the other split has an unfinished command. To keep both original panes until the end on Codex, set `TEST_RUNNER_MOON_RABBIT_LIVE_RERUN=1` independently. It uses **Show Terminal** beside the unsent question. Leaving this variable unset tests a closed source and a new sibling. See [the side-by-side results](shared-context-verification.md#check-a-live-question-in-the-original-split). Both switches are confined to the test host.

### Codex

Run `make test-codex` with Python 3 and the native Codex CLI. Set `MOON_RABBIT_CODEX_BIN` to select an executable outside your path. The command requires both tests to pass and prints their log directory under `.build/`. Each test uses a temporary Codex configuration and a loopback model.

- The stock zsh test covers startup badges, screenshot attachments, turn completion and acknowledgment, **⌘⇧U** across tabs, answering and canceling questions, and returning to the shell.
- The login zsh test opens `project 🐇` with Moon Rabbit’s history integration. It runs `codex` by name in a right split, inserts the reviewed selection into Plan mode, appends a separate paste and a final character, and verifies the exact submission on loopback. It closes the source and makes a new split while the response is paused. The question must leave the sibling draft alone. **⌘⇧U** must move keyboard and accessibility focus to the question. After **Stop**, **Show line 2** must reveal A, **Last paste** must match the original request and Escape must return to Codex. The test checks the visible web address and scrolls to an earlier paragraph of the same long response and back. The sibling command, original scrollback and login shell must still work.

For a failed login test, check `project-events.log`. A successful run records `prompt`, `paused`, `released`, `stop`, then `fact`. The model handles auxiliary title generation separately. The pause makes the split reproducible during a response. Continuous token streaming and first-install discovery need separate checks.

### Claude Code

Run `make test-claude` with Python 3 and the native Claude Code 2.1.337 binary. Set `MOON_RABBIT_CLAUDE_BIN` if the pinned executable is outside your path. [Claude Code versioned installation](https://code.claude.com/docs/en/setup#install-a-specific-version)

The test runs Claude Code beside stock zsh with a temporary profile and a loopback Messages API fixture. Claude must show a collapsed paste before Return. The fixture validates the exact question and numbered selection inside Claude's paste wrapper. Another native tab remains selected when the question arrives. After the answer, **Show line 2** must reveal A, **Last paste** must match the original prompt and Escape must return to Claude. The original shell must finish its second partial command. The private pasteboard must be unchanged.

The same test exercises the OSC 7501 handshake, the **Needs Input** badge on an unselected tab, **⌘⇧U** terminal focus, answering a question, the **Result Ready** badge, and returning to zsh. The test prints its log directory under `.build/`.

### OpenCode

Run `make test-opencode` with Python 3 and the native OpenCode 2.4.6 binary. Set `MOON_RABBIT_OPENCODE_BIN` if the pinned executable is outside your path. [OpenCode 2.4.6 release](https://github.com/anomalyco/opencode/releases/tag/v2.4.6)

The test runs OpenCode in stock zsh with an isolated profile, its standalone server, and a mock model on loopback. It checks the **Needs Input** badge on an unselected tab, **⌘⇧U** terminal focus, answering the question, returning to idle, and clearing program status on exit to zsh. The test prints its log directory under `.build/`.

## Performance diagnostics

Changes to the benchmark, Moon Prism sources or the session adapter trigger a comparison. To compare another branch with a baseline, use **Actions > Typing latency > Run workflow**. The workflow builds and measures both revisions on the same VM using Xcode 26.6.

The benchmark defaults to GitHub’s `macos-26`. Fork PRs always use GitHub-hosted runners. To use [GetMac](https://getmac.io/docs/runner-images/workflow-labels), set the repository variable `TYPING_LATENCY_RUNNER` to `getmac-tahoe` under **Settings > Secrets and variables > Actions > Variables**. Delete the variable to return future runs to GitHub. Other values also select GitHub. Exhausting GetMac credits does not switch runners automatically.

The probe runs optimized Release builds in base, head, head, base order, with eight warmup keystrokes and 60 measured keystrokes per run. A child process scrolls text and echoes each keystroke in a reserved band. ScreenCaptureKit observes the visible window at up to 60 frames per second, so latency includes frame sampling and callback delivery.

The report includes the active renderer, grid size, median and p95 visible echo latency, app CPU use (including the probe), and PTY throughput. GitHub Actions records both commits and keeps the individual samples for seven days.

On GitHub Actions, four runs of the base build measure the runner's p95 variability. The threshold is the larger of 10 ms and the spread of those four p95s. The job compares the two adjacent base/head pairs and repeats the comparison once if either pair exceeds the threshold. All four pairs must exceed the threshold to fail the check. The comparison summary starts with the verdict, also saved as `verdict.txt` alongside the samples. **Inconclusive** emits a warning and leaves the job green. Check the paired results before treating a green run as evidence of stable latency. The calibration and repeat use the Release apps built at the start of the job.

To compare two local ad hoc Release builds, run this from a logged-in Mac desktop with Python 3 available and Xcode set to a toolchain that includes Swift 6.3 or later.

```sh
MOON_RABBIT_ALLOW_DESKTOP=1 python3 scripts/latency/compare.py "/path/to/base/Moon Rabbit.app" "/path/to/head/Moon Rabbit.app" results
```

Use a new results directory and leave the benchmark windows visible and undisturbed for all four runs. Add `--check-regression` to apply the same check as CI.
