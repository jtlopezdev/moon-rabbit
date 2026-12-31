# Shared context verification log

Use the [handoff](shared-context-handoff.md) for the next check and [decision record](shared-context.md) for the intended experience. The [client boundary](#check-the-client-boundary) was tested on `codex/shared-context-evidence`. Earlier results cover the comparison menu at `29347ad` and `codex/shared-context-implementation`, which merged in #248.

**Recent checks.** [Shared reader](#check-the-client-boundary) · [Merged baseline](#verify-the-merged-app) · [PR checks and rerun](#check-the-merge-candidate) · [Pre-PR review](#review-the-input-and-receipt-boundaries) · [Complete local run](#check-the-combined-app-on-a-quiet-desktop) · [One app](#verify-one-moon-rabbit) · [Foreground Codex](#follow-both-commands-in-the-foreground) · [New live trials](#compare-check-and-the-transcript-in-release) · [Opt-in Codex results](#check-what-codex-ran) · [Integrated verification](#integrated-verification-on-december-26) · [Wrapped traceback](#keep-the-assertion-above-a-failure) · [Repeated Codex turns](#reopen-three-repeated-turns-in-a-paired-test-window) · [Expired references](#keep-closed-references-retired) · [Selected cells and Services](#read-just-the-selected-cells) · [Verify an older hit](#verify-a-hit-in-older-history) · [Selection during intake](#select-during-intake) · [Unicode cells](#keep-the-character-behind-the-painted-cell) · [Client conversions](#check-what-the-client-submitted) · [Before Return](#stop-at-the-first-unexpected-byte) · [One more fact](#answer-the-request-for-one-fact) · [Literal text](#try-literal-and-question-free-pastes) · [Held menus](#keep-a-menu-bound-to-one-continuous-selection) · [When the answer is wrong](#separate-a-valid-reference-from-a-supported-claim) · [Live split in both clients](#check-a-live-question-in-the-original-split) · [Transcript and Control-T](#compare-transcript-scrolling-after-integration) · [Ask from Keep](#ask-about-one-kept-assertion) · [Find under load](#find-the-right-row-before-another-redraw) · [Pair and hard-break gestures](#keep-the-next-key-in-the-typing-pane) · [Wrapped assertions at 40 columns](#check-the-expected-and-received-status-together) · [A claim beside the frozen lines](#keep-the-claim-and-proof-in-view) · [Disclosure and the exact paste](#limit-the-draft-and-inspect-the-last-paste) · [What the prompt comparison measured](shared-context-research.md#which-instruction-helps-an-agent-cite-the-right-line)

Unless specified, local checks use disposable synthetic inputs on Apple silicon, macOS 27.3.1 (26C91), Xcode 27.3 (27C47). The pinned CI version is 26.6 (17F113). The desktop was locked for the initial tests. Injecting the key window for AppKit dispatch allows real controls and processes to run. It cannot verify physical activation, speech or the foreground accessibility audit. Times include test setup unless specified. The repeatable client tests use temporary profiles and scripted loopback replies. The [independent Codex trials](#independent-upload-answer) used synthetic input in a blank directory and signed-in access. No existing user sessions were sampled.

Older entries distinguish the optimized prototype from the Release app at the recorded revision. For current checks, [build Moon Rabbit](development.md#run-moon-rabbit) and run the combined Release selection.

## Check the client boundary

The initial tests used `bedac75` on `codex/shared-context-evidence`. Use the [same short interaction](shared-context.md#check-a-command-result) throughout. An ordinary paired CLI gets the approved paste and can cite the selection. Reading saved results requires an explicitly paired fresh Codex session.

### Integration with the Ask themes

[The theme changes](https://github.com/jtlopezdev/moon-rabbit/pull/249) moved the reader's colors into the current window style. After integrating them at `9ce6683`, the [file-client regression](../Tests/TerminalSharingThemeTests.swift) caught a separate accessibility problem. Applying sentence case to the entire title changed `Retry.JSON` to `retry.json` in the text view's label, both on initial Check and after Find. The source menu retained the original spelling.

At `16189e6` the reader preserves literal file labels and keeps command titles in their previous sentence case. Four background Debug checks passed. Switch all five themes with the cited row selected. Check the text and background colors, visible glyphs, first responder and accessible file name. Find `policy` on line 1, then choose Done. The journal still showed one read, the next `z` went to the original shell and the clipboard was unchanged. The two Codex Find checks and the existing question and review theme test passed in the same run. The [signed-in results](#signed-in-codex-results) below predate this integration.

### Verify the integrated reader on Xcode 26.6

At `a282cb6`, 82 selected methods passed in each local background host, including 25 hosted accessibility methods. [The first hosted workflow](https://github.com/jtlopezdev/moon-rabbit/actions/runs/52111192722) passed all 31 UI audits, 327 optimized methods and 312 policy mutations. Sequoia launched the checked Release artifact. One [Debug attempt](https://github.com/jtlopezdev/moon-rabbit/actions/runs/52111192722/job/161145526005) passed 1,112 methods and 98.89% coverage before timeout. The four CLI methods still needed their separate runs.

Four Debug attempts reached the 20-minute limit at different stages. Tooling and source checks used 113–140 seconds before the Debug build. Release completed in 23 minutes against a 35-minute limit. The [paired CI phases](development.md#quality-in-github-actions) move those checks and the isolated host compilation to Release. Keep the scheme for native test batches. A local direct `.xctestrun` comparison passed the same 47 methods with identical per-file coverage, but Xcode reported ambiguous destinations.

Use the [PR checks](https://github.com/jtlopezdev/moon-rabbit/pull/250/checks) for the result on the revised workflow. Match the four agent methods to the ordinary Debug skips. Check the selected Release methods against the executed tests and verify that Sequoia opens that same artifact.

### Deterministic trials

[The second client](../Tests/Support/FileEvidenceClient.swift) has an append-only journal and file results. It has no Codex thread, turn, command or exit code. The [native fixture](../Tests/Support/FileEvidencePair.swift) records every byte at a real recipient PTY and keeps a half-typed command in a separate zsh. The journal is scripted.

- [Repeat the approved bytes](../Tests/TerminalEvidenceClientTests.swift) twice around an unrelated entry. At the client boundary the two submissions and outputs are byte-identical. At the controls each preview includes its own run label. Review, insert, observe the exact bracketed bytes, then press Return separately.
- With two files containing `limit = 25` and a source-free recap, open **Check**, **Next**, Escape, **Last paste**, Escape and **Check**. Tab moves from the text to Source and then Next. Shift-Tab returns to Source. Escape leaves the visit. Expect B line 2, A line 2, B line 2. The journal reads must be `[3, 2, 0, 3, 2]`. Index 1 belongs to the ordinary question. Verify the selected glyphs, names and lack of exit controls. Done returns to the shell. A single `z` completes `echo private-z` without touching the other PTY or clipboard.
- A repeated row in two files requires an explicit choice. Duplicate identities, changed bytes, missing completion or changed file names must never yield a new automatic jump. Two candidates after one submission leave **Check Run 1** and Run 2’s **Last paste** separate.
- **A regression found during extraction.** In the first disconnect test, Check scheduled a read, disconnect revoked the pairing before the task ran, and the test client still received one request. No result appeared. The production Codex socket already checks cancellation. The shared path now checks cancellation and the live pairing before calling the client and again before delivery. Immediate disconnect made zero requests. A second trial released a pending reply after disconnect. Neither trial restored a stale reader, displaced the shell’s first responder or changed the pasteboard.
- **Cancel before Review starts.** At `8d2554e`, moving focus back to the shell in the same turn as Review cancelled the task. It still invoked the file client's preparation method. No insertion was offered and there was no write. At `574ee81` the client received zero calls on cancellation and one on a fresh review. The [test](../Tests/TerminalEvidenceClientTests.swift) waits for the cancelled task to finish before the retry.
- **Observe both sides of input.** After an edit and Return, the child had all 311 expected bytes while SwiftTerm's completed count was still 310. DispatchIO increments the count in its callback. Both fixtures now [wait for the writer to finish](../Tests/Support/EvidenceSplit.swift) before comparing the exact file, byte count and write count. Check these before the next input. Unexpected extra bytes still fail.
- **Separate the two limits.** [The history test at `e37846b`](../Tests/TerminalCodexBoundaryTests.swift) gives one approved receipt 15 newer turns with identical user messages, command IDs and results. At position 16, eight pages of headers located the approved turn. The only two item requests named that turn. A sixteenth unreviewed copy moved it to position 17. Reopening stopped at eight pages, made no further item request, selected nothing and left Last paste intact. The [16-receipt capacity test](../Tests/TerminalCodexLimitTests.swift) covers a different limit.

### Local checks

The policy suite passed 202 tests. All 312 mutations were caught, with no timeouts, missing coverage or integrity warnings. Moon Prism passed 201 tests in each configuration and covered 2,508 of 2,523 executable lines (99.41%). SwiftTerm passed 20 parser tests. There were 224 passing tooling tests and 31 source-rule checks. Format, strict lint and independent compilation of policy and the host passed. No compiler or coverage thresholds changed.

The local checks used a background test host and automated accessibility. In a disposable checkout, compare `Sources/` byte for byte against the revision. Use the MoonRabbit scheme and the test bundle identifiers, with `LSBackgroundOnly` in the test copy of Info.plist. Assert prohibited activation and inactive app state, hide terminal windows before ordering them, ignore mouse events and dispatch fixture events within the host. Use private pasteboards. No global input or existing sessions. First cancel the disclosure without starting Codex and verify zero writes.

All 310 selected Debug methods and 108 optimized Release methods passed in that setup. Count each method once per configuration. Both totals include 25 hosted accessibility methods. Xcode discovered all 326 entries in the optimized plan, with no duplicates or missing tests. The 108 Release methods include 65 from that plan and 43 other checks. Nine repeated methods also passed. Both configurations passed the Prism linkage check. The optimized executable had no coverage instrumentation.

At `574ee81`, Xcode omitted a source file containing only protocol declarations from its report. `bedac75` colocates that contract with its only owner, the review. The rerun included all 173 app source files. Merged Debug profiles from the selected methods covered 2,396/2,465 lines across 25 changed files (97.20%), at least 90% in each, and 1,637/1,637 lines across all 48 policy files. The sample covered 10,579/13,586 lines app-wide (77.87%). Use the full Debug job to evaluate the 95% app-wide target. The normal `make build` Release bundle passed signature, identifier and symbol checks without launching or installing it.

The CLI compatibility suite passed two Codex 0.173.0 tests and one each for Claude Code 2.1.337 and OpenCode 2.4.6. They used the pinned clients with local scripted replies. LaunchServices returned `IDELaunchErrorDomain` code 20 before the first Codex host started. The same two tests passed on retry. Claude answer quality, shell parity and a scoped Claude source reader remain unverified.

The guard stopped a detached Keep test and two compact tests that request activation. Exclude them from background totals. These tests measure local first responders and real PTYs. They cannot establish desktop focus, physical keyboard behavior, VoiceOver or unaided first use. The full interactive `make check` and the 31 XCUITest audits in the merged app's record are separate.

### Live acceptance procedure

Use a fresh signed-in Codex session and a blank temporary project. Repeat [the two-command trial](#check-a-new-signed-in-turn-sequence). For a second challenge, give `east/upload.conf` and `west/upload.conf` byte-identical settings. Ask for the eastern setting and job status using separate commands. Send an ordinary unrelated question, then review the western setting. Ask for a reverse recap without tools. From the other shell, leave a newer run and `echo pending-` visible. Follow the second, first and second settings. Match every visited receipt, command ID, row and literal text against its own source. Record omitted or unsupported citations separately from navigation errors. Check the actual input stream before Return and after each action, the clipboard counter, the next shell key and server cleanup.

### Signed-in Codex results

Four new signed-in Codex 0.179.0 sessions used the Moon Rabbit test host at `bedac75`, two in Debug and two in optimized Release. All four used the inactive setup above at 720 × 482 points. The CLI ran real commands in disposable projects and generated its own replies. The questions asked for literal rows in a specified order. This measures navigation with a cooperative reply. Use [the ordinary question](#try-an-ordinary-diagnosis-question) to contrast citation quality without those instructions.

| Workload | Debug | Release | What opened |
| --- | ---: | ---: | --- |
| [Two commands, reruns and one selected row](#check-a-new-signed-in-turn-sequence) | 6/7 | 7/7 | Both commands, then runs 3 → 2 → 1 → 3, then the new selection when quoted |
| Identical settings in different files | 5/5 | 5/5 | East setting and status, then west → east → west |
| Correct automatic destinations | 11/12 | 12/12 | 22 command rows and one input row. No wrong jump |

The [first trial](#check-a-new-signed-in-turn-sequence) and [socket retest](#repeat-the-comparison-after-isolating-the-socket) reached 14/14 on the first workload. The repeat reached 13/14. In Debug the final answer cited the correct input ID and asked for the original assertion but omitted the literal row. Check offered a source choice and selected nothing. In Release the answer quoted the row and asked which value was expected. Check selected just the 23 characters under **Your lines**. The new [regression at `c0627f4`](../Tests/TerminalEvidenceClientTests.swift) covers the manual route separately. Select the printed input citation after Done and press **Show line 1**. It opens the saved input without another client read.

**Check the claim as well as the address.** In both suite trials Codex quoted the mismatch at line 9 and the return expression at line 5 of a different command. The expression `return min(45, delay)` alone cannot establish the value seven. The assignment on line 4 was visible above it. The wrapped assertion was visible with the failure. The first and third failures had distinct execution IDs. In Release the entire outputs were identical. Debug differed in elapsed time. Both recaps ran no commands. For a plausible incorrect conclusion with a valid quote, use the [region dispute](../Tests/TerminalCodexDisputeTests.swift).

**Try the same bytes twice.** Each paired-file trial read 48 identical bytes from east and west under different turn and command IDs. An ordinary question intervened. The last answer compared the settings without another command. **Check** selected the western row in Run 2. **Next** selected the eastern row in Run 1. After Done and **Last paste**, reopening Check returned to the original western execution. All six visits selected `retry_after_seconds = 25` at line 2. Neither visit to Run 1 substituted the newer copy.

**Check for side effects.** The 16 reviewed messages matched their previews, with 14 commands across them. Each of the four ordinary questions was outside the review. No ordinary turn supplied content to Check. Each of 20 pastes arrived once with its own later Return. The [input trace](../Tests/Support/AgentSmokeWrites.swift) excluded only whole cursor-position reports and saw no extra user bytes. No adjacent markers or unfinished command appeared in the reviewed messages. All 23 selections fit in the reader. Six returns to the shell appended one `z` each to the pending command after a newer passing run. Clipboard changes were zero, recording stayed paused and each private server exited.

Earlier development runs are excluded. One first attempt waited for an already present `z` and checked the second key too early. The shell trace ended with both keys. The retest waited for the full pending command and checked the exact input file before continuing.

## Verify the merged app

[PR #248](https://github.com/jtlopezdev/moon-rabbit/pull/248) merged as [`6390a96`](https://github.com/jtlopezdev/moon-rabbit/commit/6390a96bfc930d593fa583817c58a3b033182d79). Its tree matches `f270331`. Keep its [Xcode 26.6 PR checks](https://github.com/jtlopezdev/moon-rabbit/actions/runs/52032665372) and [post-merge run](https://github.com/jtlopezdev/moon-rabbit/actions/runs/52041886377) separate from the local follow-up. The two prior signed-in trials reached 14 of 14 intended destinations.

A [Debug attempt on main](https://github.com/jtlopezdev/moon-rabbit/actions/runs/52041886377/job/160940298640) saw an unexpected close sheet after the controlled child stopped and foreground ownership returned to zsh. The same [test](../Tests/TerminalShellCloseTests.swift) and close policy predate #248. On the local follow-up, 30 consecutive repetitions passed with Xcode 27.3. The [next full Debug attempt](https://github.com/jtlopezdev/moon-rabbit/actions/runs/52041886377/job/160947007498) passed on the same SHA. The cause of that one failure remains unconfirmed. Keep the conservative close confirmation for uncertain process state.

The [aggregate on main](https://github.com/jtlopezdev/moon-rabbit/actions/runs/52041886377/job/160955012733) passed. Several earlier jobs timed out waiting for a hosted runner. The final evidence matches the reviewed method names and paste counts. Release passed 316 optimized methods, Debug passed 1,096 methods across 43 hosts, all 31 automated foreground audits passed, and first-party executable coverage was 13,387 / 13,539 (98.88%). The four CLI methods skipped by the default Debug selection passed separately on the PR, whose Git tree is identical. They were omitted on the push.

## Check the merge candidate

[PR #248](https://github.com/jtlopezdev/moon-rabbit/pull/248) records the reviewed head and the [pinned checks](https://github.com/jtlopezdev/moon-rabbit/pull/248/checks). Run the checks on the head being merged. Retain the log for every failed attempt. Agent smoke tests use scripted loopback replies. The signed-in trial below is separate.

### What the first pinned run caught

On `6636609`, [Xcode 26.6](https://github.com/jtlopezdev/moon-rabbit/actions/runs/52025118256) reached all four disputed cases in Debug. The first writes matched the controlled child at 177, 1,926 and 1,748 bytes. The marked-text case inserted nothing. The [clipboard cancellation audit](https://github.com/jtlopezdev/moon-rabbit/actions/runs/52025118256/job/160859950121) passed. This run failed overall. Release stopped before it could repeat all the input cases. [Typing latency](https://github.com/jtlopezdev/moon-rabbit/actions/runs/52025118247) found paired p95 changes of +1.7 and +3.7 ms, below the 10 ms threshold.

- [Show in Terminal](../Tests/TerminalSharingInsertionTests.swift) expected the old selection to remain current when the sidebar opened. Locally a full-width window took the pane from 822 to 628 pt, advancing the revision from 5 to 6. The app correctly kept the saved text and declined the jump. `f926c49` exercises both a current source after layout and an expired source after reflow. In the second case verify the unchanged focus and the next key. Preserve the exact-presentation guard.
- [The pairing audit](../UITests/TerminalCodexAuditTests.swift) found two **Open and Pair** buttons, one in the sheet and one on the Touch Bar. Scope the click to the sheet that displayed the folder and read limits. Keep the complete consent and keyboard checks.
- A local repetition of the 15-edits test timed out waiting for either an insert button or a message containing “Can’t”. Eight immediate repetitions passed. The fixture now waits for preflight to finish, then requires an attached, focused button and reports any actual status on failure. It never retries an insertion.

### Reproduce the short display in Release

At `9821b3d` the [second pinned Release job](https://github.com/jtlopezdev/moon-rabbit/actions/runs/52029077045/job/160870880004) passed the four input cases with one completed write each of 177, 1,926 and 1,748 verified bytes and no marked-text insertion. It stopped later in [compact recovery](../Tests/TerminalDraftRecoveryTests.swift). The original 25-second request still appeared on the right. The first visible row was 15. Separately, GitHub reported [no runner acquired](https://github.com/jtlopezdev/moon-rabbit/actions/runs/52029077036) for typing latency. That attempt produced no timings. Debug and the pairing UI group also reported no runner and zero steps.

To reproduce `6ea3844`, compare both [simulated replies](../Tests/Support/LongDraft.swift) with the same 30 lines, 120 newer lines on the left, two citations and a 1220 × 448 pt final content area. In a local directed Release host, request starting heights of 666, 680, 702, 720, 738, 756 and 760 pt. At 35, 36 and 38 recipient rows the old absolute cursor move clamped to the bottom. After shrinking, the right pane began at lines 14, 15 and 17 respectively. At 39 rows or more the test passed. All displayed revisions matched the live revision. Printing eight line breaks for the footer produced line 20 at the top at all seven sizes. The original 25-second request left both grids. Checking 17 and 24, preserving the claim, rejecting the bare number and resuming the shell all passed. Both orders of the separate range test passed too. Repeating both heights and both orders three times in the directed host gave twelve exact single writes before Return, six of 809 bytes and six of 1,926. Keep the 680 and 760 pt cases in CI with real window activation. No product layout or input behavior changed here.

### End the private server with the app

One scripted peer survived abrupt test-host termination. With a disposable empty profile and no client, Codex 0.179.0 also survived at least five seconds after abrupt parent exit. Closing stdin was insufficient. `809e876` uses a [dedicated controlling PTY](../Sources/Prism/ServerProcess.swift) with no input. The app still checks the socket peer against the launched PID. The [lifetime tests](../Tests/TerminalCodexLifetimeTests.swift) keep the server alive through Disconnect. The [launch tests](../Tests/TerminalCodexConnectionTests.swift) cover a vanished directory and a child ignoring ordinary termination. The foreground audit checks process exit after terminating the fixture.

The original check at `809e876` built the adapter and launch plan with optimizations and that revision’s pinned SwiftTerm. In a throwaway parent start the stock binary with `--no-daemon app-server --listen` on its own Unix socket. Confirm the process and socket, then exit the parent without running cleanup. Six of six children stopped. One socket was still present on immediate observation. In three settled trials the PID was gone after 8–152 ms and all three sockets were absent at five seconds. A forced exit can leave an unused private directory. Normal close must remove it. Avoid scanning old sessions.

### Check a new signed-in turn sequence

**December 26, source at `809e876`.** A fresh Codex 0.179.0 thread used the [two-command workload](#resolve-the-two-command-quotes-and-keep-the-input-separate) in a disposable project with a 720 × 482 pt window. The Release test host used native controls, a directed test window, private clipboard and real PTYs. The fixture observed the headers of this one thread to wait for completion. It did not claim foreground activation. The command outputs and six replies came from the CLI and model. The review explicitly requested quotes.

| Action | Observation |
| --- | --- |
| Review five prompts and send each with a separate Return | 489, 425, 429, 413 and 382 bytes matched the respective user messages. An unrelated 47-byte question between Runs 2 and 3 received no grant. |
| Check Run 1 | The failing test opened at line 9, `AssertionError: 7 != 25`. Next opened line 5 of the separate source command, `return min(45, delay)`. This line shows the expression. The value of `delay` comes from line 4. |
| Recap without a command, newest first | Run 3 line 9, Run 2 line 5 (`OK`), Run 1 line 9. The two failure outputs were byte-identical and had distinct execution IDs. Reopening started at Run 3. |
| Ask about the selected mismatch alone | The new 23-byte selection contained only the mismatch. The answer asked which value was expected. Check opened **Your lines**, line 1. |

Seven intended visits, zero wrong jumps. TextKit checked the selected glyphs and the wrapped assertion above the failure. The recap labels, failure and pass remained visible with the newer passing shell run. Done restored the shell and the next `z` completed `echo pending-z`. Every client write matched the six pastes and six distinct Returns. No additional input or clipboard change. Last paste still matched the original recap. Shutdown removed the private directory in 79 ms. Keep [ordinary paste and Control-T](#compare-check-and-the-transcript-in-release) as the baseline. A checkable quote can still accompany a [wrong conclusion](#separate-a-valid-reference-from-a-supported-claim).

### Keep the connection private when opening another pane

**December 26, `5ff60b2`.** On `9821b3d` a [controlled terminal child](../Tests/TerminalCodexConnectionTests.swift) launched while a Check socket was open found that socket at the same descriptor. The probe inspected its type with `fstat` and read no data. Both the descriptor flag and child isolation assertions failed. [Socket creation](../Sources/Codex/CodexSocket.swift) and setting `FD_CLOEXEC` now run in one synchronous main actor operation, serialized with PTY launches. Connection, peer validation and requests stay on the worker.

The 22 non-foreground connection, review and lifetime checks passed in both Debug and Release. On the locked desktop two additional tests that require an active key window stopped at activation. Keep these in both pinned runs. The normal arm64 Release app passed deep signature verification, matching dSYM and isolated startup with an inert update URL. Lint, 25 hosted accessibility checks, 201 policy tests, 201 Moon Prism tests in each configuration and 20 SwiftTerm parser tests passed. Use automated accessibility checks only for this review. Speech, physical IME use and first-use comprehension remain unmeasured.

### Repeat the comparison after isolating the socket

The same [six-reply sequence](#check-a-new-signed-in-turn-sequence) with a fresh signed-in Codex thread at `5ff60b2` again matched all five previews and the intervening ordinary message. The ordinary turn took position 3, so Run 3 was turn 4. Test and source file, reverse recap, reopen and **Your lines** reached all seven intended rows. Once again the next key went only to the shell. Six bracketed pastes and six one-byte Returns were the only input to Codex. Clipboard unchanged. Private directory removed in 60 ms. A separate launch failed before the fixture started and produced no request. Across the two completed directed runs an offline comparison matched 14 of 14 visits, with zero wrong jumps. The local evidence archive is `.build/shared-context-pr248-codex-checks.zip`. It contains synthetic observations, screenshots and a standalone audit. It is outside the repository.

**Ordinary paste control on the same sources.** Use a fresh CLI, type the run names explicitly, paste the same four requests and two lines plus the intervening request, then press Return after each. The recap already gave the correct failure, pass and repeated failure. A wheel gesture left the grid unchanged both before and after Control-T. In the transcript, Page Up 1 showed the latest traceback, 3 the pass and 5 the first traceback and separate source output. All three were recoverable. Nine Page Ups explored the full transcript. The only additional input packets were Control-T and those nine keys. This compares recovery paths on one workload. It does not measure human speed or indicate an answer quality advantage.

## Review the input and receipt boundaries

**December 26, local Xcode 27.3.** Review from `2267e18`. Inspect the first admitted operation before sending Return or a second key. Use synthetic data with a raw PTY and separate pasteboards. Release includes all four new regressions in [scripts/check](../scripts/check).

| Reproduction | Before | Required result |
| --- | --- | --- |
| Start a promised drop, review a draft, finish the file, wait for the writer to drain and activate Insert | A second write reached the client. File batches deliberately share a foreground target. | One framed, quoted path only. Keep the file target usable, leave the receipt unset and deliver `x` once. |
| Deliver a terminal mouse-wheel report while approval is pending | The old approval still worked. The wheel path also skipped the observer for the next input after paste. | Refuse the stale action. After fresh approval a local scroll leaves the observer pending, a forwarded report ends it, and Return reaches the PTY once. |
| Submit Run 1, then edit the Run 2 paste before Return | The compact Check was disabled even though Run 1 still had a grant. | **Check Run 1** names the earlier run on screen and in accessibility. Only that turn is read. Verify the line 9 mismatch, return focus and Run 2's exact **Last paste**. |
| Submit one reviewed request, then edit 15 later pastes | Review 17 could not start because the abandoned attempts used all 16 slots. | Run 17 has only Runs 1 and 17 in scope. Sixteen retained candidates still fill the limit. The separate 16-turn header search stays bounded. |

**Changes.** [`fcd9488`](../Tests/TerminalDraftInterveningInputTests.swift) uses a session input revision independent of the shared file target. [`c7952a3`](../Tests/TerminalCodexLifetimeTests.swift) keeps one pending observation apart from the retained turns. The two before/after runs reproduced all four failures, then 22 focused Debug methods passed together in 47.126 s. The history cases used the disposable Codex peer. These reproduce additional defects, with no evidence that they caused the [original extra byte](#identify-unexpected-input-without-recording-it) or [clipboard mismatch](#check-the-first-key-after-clipboard-consent).

**First-write audit.** The [split](../Tests/Support/SharingSplit.swift) checks for an empty raw file, zero sends, zero completed bytes and unchanged clipboard before disclosure. The [paste check](../Tests/Support/LongDraft.swift) compares the entire framed payload with the child's bytes and checks writer counts both before and after pending callbacks. Look for `REVIEWED_INPUT` in the CI logs. It reports only counts, after equality and before the test issues Return. The [clipboard audit](../UITests/TerminalClipboardAuditTests.swift) checks each of the four dismissals for a distinct `x` before issuing a separate Return.

## Check what Codex ran

The [opt-in pairing](shared-context.md#check-a-command-result) is available from **Window → Pair with Codex…**. It is separate from the earlier [three-turn test-only attachment](#reopen-three-repeated-turns-in-a-paired-test-window). Tests use the ordinary AppKit controls with a real zsh and two PTYs. A local test probe observes the receiving writer, ignoring complete cursor reports. It compares every other packet, checks both sides of Return and counts changes to a private pasteboard. Use a fresh synthetic project. Never attach to an existing conversation or inspect the user’s transcript.

### Recreate the retry project

For an offline comparison, start with the [recorded investigations](fixtures/reviewed-codex.json) and [native replays](../Tests/TerminalCodexReplayTests.swift). No agent, credentials or project setup are required. A live comparison needs an installed Codex CLI and an account approved for real requests. Keep it in a disposable directory. Existing Codex settings, history and tools still apply.

Run this in a fresh Moon Rabbit shell on macOS. It writes two small Python files into a new temporary folder. It prints the command for entering that folder. It never launches Codex.

```sh
python3 -B - <<'PY'
from pathlib import Path
from tempfile import mkdtemp

project = Path(mkdtemp(prefix="mrturn.", dir="/private/tmp")) / "suite"
(project / "service").mkdir(parents=True)
(project / "tests").mkdir()
(project / "service/retry.py").write_text("""def next_delay(remaining, server_wait=None):
    if remaining < 1:
        return None
    delay = 7
    return min(45, delay)
""")
(project / "tests/test_retry.py").write_text("""import unittest
from service.retry import next_delay


class RetryPolicy(unittest.TestCase):
    def test_default(self):
        self.assertEqual(next_delay(2), 7)

    def test_rate_limit(self):
        self.assertEqual(next_delay(2, 25), 25)

    def test_exhausted(self):
        self.assertIsNone(next_delay(0, 30))

    def test_cap(self):
        self.assertLessEqual(next_delay(2, 60), 45)
""")
print("cd", project)
PY
```

1. Use the printed `cd` command. Choose **Window → Pair with Codex…**. Confirm the folder and the limit on turn reads. In the working shell run `printf '%s\n' PRIVATE-BEFORE 'Retry-After: 25' 'The upload retried after 7 seconds.' PRIVATE-AFTER`. Select just the two middle lines.
2. Follow [the workload](#live-responses-across-reruns). For the ordinary questions use the text between `Question` and the next blank line in `paired → ordinary-questions → turns` in [the fixture](fixtures/reviewed-codex.json). Moon Rabbit supplies the remaining text. Reuse the draft for questions 1–4. Insert exactly once each time and press Return separately.
3. For the fix, edit only the last line of `service/retry.py` to read `    return min(45, server_wait if server_wait is not None else delay)`. Restore the original last line for the regression. Between the second and third review, enter “Please say only INTERVAL. No tools or commands.” directly in Codex. Give it no grant.
4. After the recap, apply the fix again. Run `python3 -B -m unittest discover -s tests` in the working pane and leave `echo pending-` unsubmitted. Check in reading order, then Done and `z`. Reopen the earlier failure. If the answer quoted only the status, use ⌘F on `AssertionError: 7 != 25`. Choose **Ask** on just that row for question 5.
5. Score the exact command, line, what the quote establishes, visible context, extra input and clipboard separately. Traceback paths and durations can vary. Keep the two failed runs distinct even if both are byte-identical. Close the disposable session after the trial.

The recipe was checked locally with Python 3.15.2. Four successive runs exited 1, 0, 1, 0. After replacing only the temporary path, the failures matched both saved tracebacks and the passes matched the two local checks. The captured sizes were 565 and 102 bytes respectively.

### Live responses across reruns

**Workload.** Use stock Codex CLI 0.179.0 with a new thread in a disposable directory. The signed-in trials used read-only mode with approvals set to never and optional integrations disabled. The test harness waited on turn headers for measurement. The shipping experiment has no reply watcher. Use a 720 × 482 point outer window and a 40-column TUI. Put private markers on either side of the two selected lines. The only selected text is `Retry-After: 25` followed by `The upload retried after 7 seconds.`

1. Ask Codex to run `python3 -B -m unittest discover -s tests` and separately read `service/retry.py` with `cat`. Ask for the exact failure and return line in that order. The code ignores a server wait and caps seven at 45.
2. Honor the server wait, rerun only the tests, then type an ordinary request directly in Codex asking it to say INTERVAL. Restore the original code and rerun. Keep each reviewed request in the original draft.
3. Request a recap in order 3, 2, 1 with the exact assertion or OK and no commands. In the other pane restore the fix, run the passing tests and leave `echo pending-` unfinished. Check the recap, follow the sources in order, return with Done, type `z`, inspect Last paste and reopen the failure. Check for stale input before cleanup.
4. Choose Ask on just `AssertionError: 7 != 25`. Ask whether that line alone tells which value was required, requesting one missing fact and no commands. Review again and inspect the new answer. The new review has just its own grant. The client still has its previous conversation.

**Development trials.** In the first six-reply foreground Debug run, the five reviewed previews were 469, 405, 409, 393 and 362 UTF-8 bytes. Both commands opened in reply order. Both failed assertions were identical. A timing line differed. A second trial added 15 bytes of prompt instructions. Both full failure outputs then matched, including timing, but Codex grouped the first two quotes below a standalone heading. The earlier reader declined to jump. Both recap checks independently reached 3 → 2 → 1 with zero wrong runs. Both final answers asked which value was expected. Both initially missed automatic return to the quoted input. The next build retained the shorter wording. Support the grouped form and a single exact selection citation on a no-command answer, each with [negative tests](../Tests/Policy/EvidenceQuoteTests.swift).

**Optimized foreground trial.** In a fresh prototype test host with native controls and real PTYs, all five reviewed prompts matched their new Codex user messages. The byte counts were 469 / 405 / 409 / 393 / 362. An ordinary 47-byte request sat between the second and third reviewed submissions. Every paste went out in exactly one bracketed packet (+12 bytes), followed by a separate one-byte Return. The probe found no other user input to Codex or clipboard changes. All six responses were model-generated. The window stayed key. The private server and directory were gone 54 ms after closing.

| Observation | Saved source and result |
| --- | --- |
| Initial multi-command answer | Two commands recorded. The response used `Run 1 failure —` and `Run 1 return —`. Check offered a source choice. Both automatic locations were missed, with no wrong jump. |
| No-command recap | Check opened Run 3, exit 1, line 9. Next opened Run 2, exit 0, line 5. Next opened Run 1, exit 1, line 9. No additional Next. Zero wrong runs. The complete 565-byte failures matched and their command item IDs differed. The intervening request never appeared among results. |
| Visibility | At 720 × 482, all three claims remained legible below the 355 × 152 reading. TextKit 2 confirmed the selected glyphs and the wrapped assertion above both failures. The initial selection and the passing rerun stayed visible on the left. |
| Return and question | Done returned to zsh. Only the left pane got `z`. Last paste equaled the recap request. Reopening Check and selecting Ask exposed just 23 characters. The new review contained only its own turn. “No. Which value was expected?” was a useful follow-up. Its saved row opened at **Your lines** line 1. |

[Recap beside the earlier failure](images/check-reruns/recap.png) · [New draft from one selected row](images/check-reruns/ask-row.png). The reply also attached the selection ID to all three results. That ID identifies the original two input lines. It does not support a later pass. Score the response separately from the successful command lookups.

### Resolve the two command quotes and keep the input separate

**Prompt trial.** Two additional isolated Codex TUI runs used the same disposable workload. One changed the instruction to reserve the MR reference for the selected lines (+20 bytes for the two-line case). The other named *Your lines* directly (−1 byte). Each gave seven explicit command locations across the first three answers and the recap. Both asked a useful question about the missing fact. Only the first cited the supplied row in the last answer. Keep that wording for the opt-in path. These were single observations with questions that explicitly asked for quotes. They say little about an ordinary conversation.

**New optimized foreground run.** Repeat the workload with the revised prompt and unmodified signed-in Codex CLI 0.179.0. Use the native AppKit controls and real PTYs in the prototype Xcode test host at 720 × 482. Five approved prompts matched the five corresponding user messages at 489, 425, 429, 413 and 382 bytes. The additional ordinary message was 47 bytes. All six answers were model-generated. The receiving writer saw 501 / 437 / 59 / 441 / 425 / 394 byte bracketed pastes, each followed only by its own one-byte Return. No additional user input, adjacent markers or clipboard changes. The private server and temporary directory were gone after 48 ms.

| Actual visit | Expected source and observation |
| --- | --- |
| [Check and Next on the first answer](images/check-reruns/command-row.png) | Run 1’s test, exit 1, line 9 (`AssertionError: 7 != 25`), then its separate `cat`, exit 0, line 5 (`return min(45, delay)` with the original four spaces). Both exact. Next disappeared. |
| [Check on the recap](images/check-reruns/live-recap.png) | Run 4 executed no commands. The reader opened 3:9 → 2:5 (`OK`) → 1:9. Both 565-byte failures were identical, with distinct turn and execution IDs. The per-visit cache contained two, then three, then four reviewed turns. The ordinary request had no grant. |
| Visible text and return | All three claims were legible beside the 355 × 152 reading, the wrapped assertion and the selected mismatch. The shell showed a newer passing result. Done returned there. Its input record ended in `echo pending-z`. Last paste matched all 413 bytes of the recap. Reopening returned to 3:9. |
| [Ask about the selected row](images/check-reruns/your-row.png) | Only `AssertionError: 7 != 25` (23 bytes) became evidence. The new review held only Run 5. With no command, Codex asked “Which value was expected?” and quoted the input with the correct line reference. Check opened **Your lines**, line 1. Done returned to Codex. |

Seven intended visits, including the revisit and the supplied line, seven exact locations, zero wrong jumps. Selection citations appeared only on the supplied row. This measures routing and one useful clarification. It does not establish correctness of other answers or prove that the paste caused a command.

### Try an ordinary diagnosis question

**Partial foreground trial.** Remove the explicit quote request from the question. Ask “What failed and why?” alongside the same two commands. The first response explained the hardcoded seven seconds correctly. It prefixed the two input lines with Run 1, attached the exact MR line and a two-line MR range respectively, then quoted two actual failure lines under Run 1. The earlier version treated both input quotes as misses. It opened both failure rows correctly at lines 3 and 9. The Mac locked after the ordinary third message. The host stopped on its key-window assertion with the expected six input packets and no clipboard change. Exclude this run from complete recaps.

**Controlled reproduction.** [The mixed-input test](../Tests/TerminalCodexInputQuoteTests.swift) repeats both address shapes and a command quote. A valid MR suffix on the answering run can now identify an exact full input row inside its range. Earlier run names cannot redirect to supplied lines. Keep all matches from the named turn. When a command also printed the row, the test requires a choice between the two named sources and verifies each one. Neither choice wrote into the receiving PTY or changed the private pasteboard.

**Complete optimized trial at `d7ec17f`.** Use the same questions without any user request for quotes. The five reviewed requests measured 441 / 411 / 407 / 404 / 330 bytes. Each matched the corresponding message in a fresh signed-in Codex 0.179.0 conversation. An ordinary 47-byte request followed the second review. All six replies were model-generated. The real recipient in the native prototype Xcode host received 453 / 423 / 59 / 419 / 416 / 342 byte bracketed pastes. Each required a separate one-byte Return. No other user bytes or private clipboard changes. The private server and directory were gone after 52 ms.

- “What failed and why?” produced two references to the supplied lines, then three exact rows in the failed test command. Check opened **Your lines** 1, then 2, then Run 1 lines 3, 9 and 14. The second input reference covered lines 1–2. Its quote matched only line 2. The answer identified the hardcoded delay. The other command was available by name, with no quoted return row to jump to.
- “How did those three test runs compare? Summarize them newest to oldest.” gave [a no-command recap](images/check-reruns/status-recap.png). Check opened Run 3 line 14, Run 2 line 5, Run 1 line 14. Two identical 565-byte failures, two different turn and execution IDs. The passing run said `OK`. All three claims, the newer shell pass and the unfinished command remained visible at 720 × 482. A literal probe for `7 != 25` missed because the visible text said “7 seconds instead of 25.”
- The status quotes support failure or success. To check the numbers, use the underlying result. Done returned to the working shell. Its next key produced `echo pending-z`. **Last paste** still held the 404-byte recap. Check reopened Run 3 line 14. Selecting Run 3 and using ⌘F located the exact mismatch at line 9. Only those 23 bytes went into the new draft.
- The follow-up review contained just Run 5. [The model asked which value was expected](images/check-reruns/one-fact.png) and cited the supplied row. Check opened **Your lines** 1 and Done returned to Codex. Ten automatic visits including the revisit matched their intended sources and rows, zero wrong jumps. Count the explicit Find separately.

**Offline replay.** The [two signed-in trials and transcript control](fixtures/reviewed-codex.json) are inert synthetic data. The [native regression tests](../Tests/TerminalCodexReplayTests.swift) use a disposable peer. They replace the local MR token with the new selection’s ID and check all other preview bytes. Each recorded command is text. The shell prints a new pass and keeps the unfinished command. The fixture uses local names for turns and executions and `<work>` for the project folder in tracebacks. Output byte counts precede that substitution. The two Debug replays passed in 3.811 and 4.069 seconds. These times exclude inference. Adding the recorded packet sequence and submission count, then repeating each replay and both Find regressions three times, gave twelve passes in 32.930 seconds. The peer did not receive additional user bytes.

A local evidence bundle at `.build/shared-context-codex-trials-d7ec17f.zip` contains the two complete reviewed trials above and the transcript control. Extract into an empty directory and run `python3 -B audit.py` there. The self-check reproduced 7 and 10 exact visits and the three transcript pages. The export uses local aliases for identifiers and omits the account and working directory. These are small synthetic trials. An address can be exact even when its quote does little to establish the explanation.

### Look past the status line

[The controlled test](../Tests/TerminalCodexFindTests.swift) starts at the overall status on line 14, then uses ⌘F and Return on `AssertionError: 7 != 25`. At 720 × 482 the [original view](images/check-reruns/before-find.png) still read “Line 14” and clipped the expression above the mismatch by 14 points. Two buttons said Next. A missed search left no visible explanation.

The [updated view](images/check-reruns/after-find.png) reads “Line 9” visually and through accessibility. It shows the wrapped expression and the highlighted mismatch together. Ask takes only the selected 23 bytes. **Show in Check** restores both the highlight and its context. [A miss](images/check-reruns/missing-row.png) leaves the search field active, clears the selection, displays “No matches” and performs no new lookup. Escape returns to the reading. Next then visits the previously quoted source in the other command. The recipient bytes and clipboard count stay unchanged. This is a replay of the problem observed in a real answer.

### Compare ordinary paste and the transcript

Give the same five tasks through plain paste with manually supplied run names and the same two-line excerpt. No Check or model-side scoring control. Use the same separate Return, newer passing job, partial shell command, window size and CLI. Two early foreground trials lost key status and stopped. The completed Debug and optimized comparisons used directed AppKit events in a background test window. They do not establish keyboard focus under activation.

In the optimized prototype the five plain messages were 238, 174, 47, 178 and 162 bytes. Codex gave a correct, fully visible three-line recap. One four-step upward wheel gesture on the live page and one inside Control-T left the view unchanged in this setup. Control-T then Page Up reached the actual Run 3 traceback on page one, Run 2’s test output on page three and Run 1’s traceback and `cat` output on page five. Both failed assertions included the wrapped expression. In the Debug comparison the start of that first expression needed page six. The probe continued through nine pages to measure the end. Its extra packets were exactly Control-T and nine Page Ups. The shell input and clipboard were unchanged. These counts describe this path through one transcript. They do not measure how fast a person can complete the task.

### Challenge a claim about the wrong region

[The disputed row beside the claim](images/check-reruns/wrong-region.png) is a scripted control. The [test](../Tests/TerminalCodexDisputeTests.swift) uses the [disputed measurement](fixtures/check-reruns.json) and swaps only the conclusion about the last observation. The authentic-looking wrong conclusion reads “Hold SFO. Shard 2 exceeded 400 ms.” **Check** opened Run 2’s `sfo|2|391` on line 4 with the policy in view. **Next** reached Run 1’s second command, line 1, `sfo|2|400`. The final step opened **Your lines**, `sfo2|2|531`. No further Next was offered. A fresh Ask contained only that row and the new question. The earlier receipt stayed intact. No new bytes or clipboard writes followed. This tests observation and routing. [First-use judgment](shared-context-handoff.md#can-a-person-catch-the-wrong-region) still needs people.

**Matched offline comparison.** The [facilitator's exercise](shared-context-handoff.md#can-a-person-catch-the-wrong-region) gives the same three reports for a region in either route. The two cases use identical summary wording apart from the region and numbers. Both recommend a hold. Only PDX exceeds the limit. In the [plain SFO transcript](images/check-reruns/practice-paste.png) both decisive values and the policy are already visible. [Check](images/check-reruns/practice-check.png) highlights the 391 ms row and keeps the whole recommendation and the policy on screen. The [follow-up](images/check-reruns/practice-challenge.png) questions just the other region after finishing the pending shell command.

A separate XCUI driver in a disposable copy of `c71be29` used the launcher's generated shell and response files and the dedicated Accessibility build. The first attempt failed to find **Open and Pair** once. Require the practice app to be foreground and the confirmation button to exist before clicking. With these conditions all four 720 × 482 tasks passed, two per route. Each made three pastes with three independent Returns, 842 total recipient bytes per reviewed case or 69 per plain case including framing. The Check route followed Run 2 line 4 → Run 1 line 1 → Your lines line 1 twice in each case, with no wrong destinations. The next `z` finished `pending-z` on the left. The new question sent no bytes and the private clipboard was unchanged on that route. Plain paste used one deliberate Copy. No command printed by the peer is executed. These are interaction checks with scripted replies. First-use accuracy, speech and time to decision remain open.

I repeated the first two tasks in the [published launcher sequence](shared-context-handoff.md#can-a-person-catch-the-wrong-region) with the Accessibility app built at `237cf45`. Launch from a shell. Launching from inside the sandboxed UI test runner prevented `xcrun` from starting. An independent UI driver attached to the dedicated practice window for `check A` and `paste B`. Both opened at 720 × 482. In Check it followed Run 2 line 4, Run 1 line 1 and the supplied `sfo2` row. Both launches ended with four affirmative reports, covering the count, chosen row without private markers, exact paste and Return framing, and the next key in the working pane. These trials used the offline peer and no live account.

### Native regression checks

The [controlled peer](../Tests/Support/CodexStub.swift) uses a private local socket and a raw TUI on the actual PTY. Its trace includes every attempted request after initialization. [The rerun test](../Tests/TerminalCodexRerunTests.swift) checks that no item was read before Check and that the ordinary third turn never supplied items. Check fetched turns 5 and 4. Next fetched turn 2, then both pages of turn 1. The two identical failures had different turns. The test checks the glyph bounds, visible expression, keyboard destination, exact last paste and next shell byte.

The first combined run timed out waiting for one turn ID. Six isolated repetitions passed. The test now checks that the exact receipt remains installed and distinguishes an explicit refusal from a missing response. A keyboard repeat also checked for the reader immediately after Space and failed once. Require a real foreground key window and an enabled focused control, check for unintended input and await the resulting visible row and focus. Ten keyboard repetitions passed. Editing from Last paste then exposed a stale Run 1 prefix beside Run 2’s new question. Replace the entire short prefix on edits and destination changes. The [preview regression](../Tests/TerminalCodexReadingTests.swift) compares the preview, paste and receipt. Four repetitions each of keyboard, interrupted reads, wrong region, reruns and preview passed together. Retain the checks for both earlier timing observations.

**Follow-up checks.** The [boundary tests](../Tests/TerminalCodexBoundaryTests.swift) cover an unfinished turn, a different pairing, a wrong first message, changed Unicode spelling, an oversized frame, the cumulative byte cap and the last allowed page. The [insertion tests](../Tests/TerminalCodexLimitTests.swift) cross the 16 KiB framed limit by one byte and fill the 16 retained receipts. The first fixture waited for a collapsed Check while the draft was expanded. Use Show Terminal and verify the actual first responder before Return. The seventeenth review left the previous receipt in place. Closing the draft freed capacity and the next name was Run 17.

**Controls during a change.** In the [native control test](../Tests/TerminalCodexControlTests.swift), an earlier source menu could replace an already advanced reading. A mouse action on Ask could open a draft from B when the selection moved from A to B between press and dispatch. Check the active menu and the originating controls. Bind Ask to the same view and ranges through release. Use a laid-out control in a foreground key window, interpose the change at action delivery and verify a fresh press still works. Both tests passed five repetitions with no extra bytes.

**Advance during a read.** In the [controlled interruption](../Tests/TerminalCodexInterruptionTests.swift), the recap’s first quote named Run 1’s failed assertion. Its second named a nonexistent row in **Your lines**. Hold the first item page of Run 1 and press **Next**. Before the fix, the local miss appeared, then the earlier read requested page two, froze Run 1 and replaced the miss with the assertion. The server saw three item requests in order, recap, Run 1, Run 1. Cancel the pending read at navigation even when the new lookup needs no server. Use a later header request on the serial peer to ensure the paused read has drained. In five Debug repetitions the server saw only recap and Run 1. The miss retained focus, there was no frozen earlier result, **Done** returned to the invoking CLI and the byte, write and clipboard counts held. This was a scripted native test.

**When two commands look alike.** A checked quote appeared in the first row of two jobs, both with exit 1. One command was `./lint && ./tests`. The other had a newline after `&&`. `f9a769f` compared the full command strings for repetition, then folded newlines when showing the picker. It offered two identical names. A second test uses a common long prefix with `--region sfo` and `--region pdx` further along. An early compact preview hid both regions. Keep the full names, place the distinguishing number first and compare only the visible beginnings for that hint. Preserve the exact command when inspecting details.

The [new navigation test](../Tests/TerminalCodexNavigationTests.swift) reproduced the identical titles in a separate native Debug host. With the change, choose the second job, the first and the second again through the real **Source** menu. In both cases the displayed text, turn item and original command agreed with the choice. The detail reader kept the line break. Both pages were read once. The writer and private clipboard stayed unchanged. Five related methods passed in 13.497 seconds, including stale menu actions, three matches within two commands, an input row repeated by a command and returning to the source of a question.

A separate optimized Swift probe varied four spaces after `&&` in `./a && ./b && ./c && ./d && ./e` independently between space and LF. All 16 jobs had the same exit code and first output row. Before the change, both the row menu and the list of commands had one distinct name each. Both now have 16. A command ending in the words “· Occurrence 1” no longer shares a name with its neighbor. The command names from the two [recorded trials](fixtures/reviewed-codex.json) stayed unchanged across all eight executions. These are string comparisons. Only the native trials exercised menu actions.

**Foreground accessibility.** The [new XCUI journey](../UITests/TerminalCodexAuditTests.swift) uses a disposable scripted peer. It exercises the permission sheet, Return, Space, separate TUI Return, Check, keyboard traversal, Next, Escape, the next shell key, and asking about a single line. The macOS 27.3 [sheet audit](../UITests/TerminalAccessibilityFixture.swift) initially counted an unbroken folder path as one word even though it occupied three lines. Predict wrapping from the exact verified text, font and label width and require all glyphs in the rendered check. Keep the 4.5∶1 threshold. Use the [same field-editor control](#audit-an-edited-question) during follow-up typing and the full hierarchy check after Escape. The first complete pass took 25.190 s. Three new folders passed in 25.338, 24.727 and 25.043 s. The lowest measured title and body contrasts across these four runs were 11.67∶1 and 4.94∶1. Human VoiceOver speech remains open.

**Search and sheet audit.** Two Xcode runs stopped before starting tests while the system required local Automation Mode authentication. On the next run, a random folder name had a five-pixel gap between glyphs in a single word. The screenshot measured 4.94∶1 in that line and contained 63 apparent words against 62 expected. The controlled project now uses “Upload Retry Service Integration Tests” in the test runner’s temporary folder. Create it exclusively. Exercise real spaces and wrapping. Preserve the exact folder comparison, all words and the unrounded 4.5∶1 limit.

With an active Find editor, XCTest also reported the [temporary parent mismatch](#audit-an-edited-question). Check the field, its owner, value, actions and feedback during entry. Then click the displayed command and run the complete audit while that same query and “No matches” remain visible. Search the first and second rows, close Find and recheck the full tree. The extended native XCUI case passed in 34.107 s, then three consecutive runs of 34.178, 34.117 and 34.132 s. The measured minima were 11.67∶1 for the title and 6.33∶1 for the body. This audit used a scripted local peer.

**Connection settings and coverage.** The run at `0d18e1b` completed all 43 Debug batches. Its coverage check then refused a missing file, `CodexOptOut.swift`. Xcode omitted the file containing only a stored list. Assemble the capabilities beside that list and have the scripted peer require the opt-out, 88 distinct entries and the specific item, command, turn, thread and account exclusions. In a temporary empty home, run `codex app-server generate-json-schema --out DIR` with and without `--experimental`. Both `ServerNotification.json` files from 0.179.0 contained exactly the same 88 method names as the app. No missing or additional names. The two native replays and wrong-peer checks passed together, with full coverage of the opt-out file. Repeat the schema comparison when testing another CLI version.

### Test the scope of a repeated quotation

The two [recorded recaps](fixtures/reviewed-codex.json) quote two identical failures separated by a pass. In a separate optimized Swift control at `2384d09`, reuse the recorded rows and execution item IDs. Reverse the first turn’s execution list. Assign the three sources to any increasing triple of run numbers from 1 through 15. Treat Run 16 as the no-command recap. Try all six quote orders and each subset of the three eligible sources. Only the eligible labels should remain, in the order given. Require the exact item, line and literal characters. Also try the same quote against a different result, including the other identical failure.

Across 455 label combinations × six orders × eight subsets × two kinds of quote there were 43,680 cases. All 65,520 eligible references matched the intended items and rows, all 65,520 excluded references were absent and all 65,520 attempts against a different result were rejected. The control exercises the production quote and result rules. It supplies the authorization set directly. Pair lifetime, actual server reads and input need the separate native tests. These are generated cases based on two replies, with no new model requests.

### Cost of the opt-in session

In a separate disposable CLI study, 16 alternating pairs compared direct `--no-daemon` with a dedicated server and remote TUI, both at startup without requesting an answer. Median readiness was 383.22 and 414.90 ms respectively. The median within-pair difference was +30.19 ms. The paired range was 374.95–760.26 ms. Summed process RSS rose by a median 39.57 MiB within pairs and can count shared pages twice. These are local launch probes, independent of AppKit presentation.

An earlier scripted pagination probe read 7,296 bytes of headers. Cumulative item bytes across recap, replay, patch, baseline and a revisit were 1,319 / 4,152 / 6,529 / 9,363 / 9,363. A repeated row on a later page raised the total to 10,527. Reading just the first page would have hidden ambiguity. The app reads all bounded pages for a requested turn, adds earlier turns on demand and reuses them within that visit. Reopening Check revalidates the turn against its frozen result.

## Integrated verification on December 26

### Check the combined app on a quiet desktop

**Local result at `973cd8f`.** A clean `make check` passed in one run on the implementation branch, including main at `0e884f9`. The production sources, Moon Prism package, project, resources and build scripts match `66b5bf9`. The two later test changes retain the [first key after clipboard consent](#check-the-first-key-after-clipboard-consent) and a [reference containing 391](#distinguish-a-measurement-from-digits-in-a-reference).

| Selection | Result |
| --- | --- |
| Moon Prism | 201 tests passed in each configuration. |
| Tooling and source rules | 224 tooling and 31 rule tests passed. Formatting, lint, the isolated policy compile and the independent app host checks passed. |
| Debug | 43 fresh hosts ran 1,092 methods. 1,088 passed. The four client methods skipped in this selection passed in [separate loopback runs](#verify-one-moon-rabbit). |
| Debug coverage | 13,311 / 13,458 executable lines in 169 files (98.91%). All 1,640 policy lines and 1,234 / 1,259 lines in `Sources/Codex`. Every file cleared its minimum. |
| Foreground | 31 / 31 accessibility audits passed in 500.5 s. The [two-line delayed answer](../UITests/TerminalDraftAuditTests.swift) took 40.363 s. [Check → Ask about a row](../UITests/TerminalCodexAuditTests.swift) took 33.913 s. Times include setup. |
| Release | The checked application passed startup and activation. 14 isolated optimized hosts ran all 308 selected methods. All passed. Parameterized tests count once per method. The Debug and Release selections overlap. |

**Focus and input.** Before the gate, the [Ask mouse test](#require-a-key-window-for-the-ask-press) passed 12/12 iterations with no competing input. The gate retained all key-window and write-count requirements. The [Metal shutdown](#repeat-the-input-checks-with-an-active-window), clipboard, disputed-region and delayed-click cases passed. No new unplanned input appeared. A successful gate cannot establish which events caused the original extra bytes or clipboard mismatch.

**Local artifact.** The checked `Moon Rabbit.app` carries the exact source revision and normal bundle identifier. Its ad hoc signature passed strict verification and the arm64 dSYM matched. A second launch blocked the supported client paths and profiles. Moon Rabbit opened its terminal and kept workspace writes in memory. After extracting the local app and symbols ZIPs, the executable, property list, revision and DWARF bytes matched the checked files. The extracted app passed strict signature verification. See the [separate update and packaging checks](#verify-one-moon-rabbit).

**Evidence.** The local `.build/shared-context-evidence-973cd8f.zip` contains the method-level results checked against Xcode, source coverage, build identity, independent client and policy results and the controls for the interrupted runs. Its `artifacts.csv` gives checksums for `MoonRabbit.zip` and `Symbols.zip` in `.build/check.veA6hksF/roundtrip.WCU1WOT6/` and for the separate [real Codex trials](#follow-both-commands-in-the-foreground). Reproduce the tests from the checkout without relying on these local ZIPs. Xcode 26.6 CI, physical input-method choice, spoken VoiceOver output and first-use decisions still need independent validation.

### Verify one Moon Rabbit

**Integration.** The implementation branch includes main through `0e884f9`. `58c8081` applies `10c1ea3` to the later input and menu fixes. The [Release selection](../scripts/check) has one entry for each of 304 distinct methods in the former 67- and 295-method lists. Two methods changed names. Four additional checks cover the [initial and malformed recording settings](../Tests/TerminalCopyActivityTests.swift), the [application queue](../Tests/TerminalDraftInputTests.swift) and [visually similar commands](../Tests/TerminalCodexNavigationTests.swift). Each optimized host uses `local.moonrabbit.optimized-tests`. This keeps normal preferences separate.

**Defaults.** `66b5bf9` starts the recorder paused in the product and in the test fixtures. A missing key, the string `false`, the number zero and arbitrary bytes all left the totals at zero and the event log empty. Resume stored Boolean false. Recording then remained enabled after relaunch. Fourteen focused Release tests passed. Tests that need active recording enable it explicitly. The [accessibility harness](../UITests/TerminalAccessibilityFixture.swift) keeps the same commands available, isolates both pasteboards and uses a fresh defaults suite.

**Release package.** With a clean working tree at `66b5bf9`, run `MOON_RABBIT_UPDATE_FEED_URL=https://example.invalid/appcast.xml make build`. The app kept `io.github.jtlopezdev.moonrabbit`, minimum macOS 15.0 and the existing single-instance setting. The arm64 executable and dSYM UUIDs agreed. Run [package-app](../scripts/package-app) with a local ZIP destination and [package-symbols](../scripts/package-symbols). After expansion, the executable and revision stamp matched the original bytes. The expanded copy passed strict deep code-signature verification. [The startup probe](../scripts/check_release_startup.py) launched it with network access denied, a controlled login shell and in-memory preferences. It confirmed the existing theme migration, menu including Check for Updates, the Moon Prism window and a workspace save. No installation, live update, Developer ID signing or notarization was attempted.

**Local launch without a client.** A second `make build` used the default empty feed. It had the same arm64 UUID, revision stamp, bundle ID and strict signature result. A disposable extension to the startup sandbox denied file reads for `codex`, `claude` and `opencode` in all three lookup directories, and for their profiles under the user's home. Only the app and fixture shell could execute. Launch, the terminal, the workspace check and the menu with no update offer all passed. This simulates absence. The CLI binaries stayed installed.

**Compatibility.** In a separate activation fixture with the Release metadata and a unique test ID, the running process received an opened folder. Opening the alternate copy reused that process. Twenty focused optimized methods passed, including [workspace restoration](../Tests/TerminalWorkspaceRestorationTests.swift), [theme restoration](../Tests/TerminalThemeMenuTests.swift), [a local Sparkle feed](../Tests/TerminalUpdateTests.swift) offering 99.9.9 and both empty-feed cases. Canceling the permission sheet and simulating a missing Codex left one live shell with zero process writes and an unchanged clipboard. The test dismissed the offer. It never installed an update.

**Initial test selection.** Xcode discovered all 308 optimized methods. The ten-method [input and command check](#identify-unexpected-input-without-recording-it) passed in 12.347 s. A twelve-repetition run lost the key window when the Mac locked. Nine attempts at the traceback case stopped at activation. The UI test app compiled, then macOS required local authentication to enable Automation Mode and test enumeration failed. With the desktop locked, 284 Release methods in 13 hosts passed in a separate selection. The remaining 24 methods needed a separate foreground run. The full test plan retains real activation checks.

**Partial Debug coverage.** The same preflight exercised 1,055 Debug methods in 42 fresh hosts. 1,051 passed. The four client methods took their expected skips and passed in separate loopback runs. Of 1,092 discovered methods, 37 remained for active windows. The partial measurement covered 13,224 / 13,458 lines (98.26%) across 169 files, including all 1,640 policy lines. Four files missed their individual minimums in this selection. Use the full suite with key windows for a coverage verdict.

| File | Lines in the background selection |
| --- | ---: |
| `CodexKeyboard.swift` | 10 / 21 |
| `TerminalAskButton.swift` | 87 / 99 |
| `TerminalDraftCheck.swift` | 43 / 50 |
| `TerminalDraftKeyboard.swift` | 55 / 82 |

The local `.build/shared-context-preflight-66b5bf9.zip` keeps the selected and outstanding lists, individual results, old-to-new test names, partial coverage and isolated launch checks. The [full run](#check-the-combined-app-on-a-quiet-desktop) covered the remaining 37 Debug and 24 Release methods. These selections overlap. Keep them distinct from both the 31 UI audits and the 25 hosted accessibility tests.

**Independent checks at `66b5bf9`.** Both Moon Prism configurations passed 201 tests each with 2,508 / 2,523 lines covered (99.41%). All 201 policy tests, 20 SwiftTerm parser and command-history tests, 25 hosted accessibility tests and the 31 source checks passed. The 224 tooling tests also passed. A fresh `make test-policy-mutations` at the documentation checkpoint `374dd2a` exercised and rejected all 312 mutations, with zero timeouts and no integrity warnings. The ten [loopback client runs](development.md#agent-smoke-tests) passed all 15 methods. Nine covered shared selections with Codex 0.173.0 and Claude Code 2.1.337. The other six covered Codex and OpenCode 2.4.6 status. These used the real clients with scripted replies. No independent Claude answer was tested.

### Repeat the input checks with an active window

**Unlocked desktop, December 26.** The system enabled Automation Mode just after the first unlocked enumeration timed out. Two subsequent discoveries in the prepared accessibility host returned the same 31 unique methods. All three foreground tests covering Copy Activity, Copy at the margin and Engine Activity passed, including explicit Resume.

**Optimized host.** All 24 methods outstanding from the [initial Release selection](#verify-one-moon-rabbit) passed in groups of 20 and four. Separately, the [four input methods](#identify-unexpected-input-without-recording-it) each completed 12 iterations in the same Release host. The original group of 20 also passed. These selections overlap. No unplanned application keys or recipient mismatches were reported. The original extra byte remains unattributed. Keep the first unexpected write and an unexpected key count as independent failures.

**Full suite at `5d09e97`.** The first 13 Debug batches passed. Both recorded Codex investigations and the queued-key control passed. Batch 14 stopped at [the Metal retirement test](https://github.com/jtlopezdev/moon-rabbit/blob/5d09e97/Tests/TerminalMetalShutdownTests.swift). The closed view was still retained after five seconds while a frame's completion was deliberately held. The fixture and SwiftTerm pin match main. The same test passed 20 isolated repetitions with the original timeout. Keep the failure distinct from recipient input.

**Metal retest.** The same 20-method batch passed in 14.286 s with the retirement test taking 81 ms. It also took 81 ms in the full Debug run at `c43a372`. The timeout and the fixture are unchanged. The cause of the earlier timeout is unknown.

### Check the first key after clipboard consent

**Full suite at `c43a372`.** In 43 Debug hosts, 1,088 methods passed and the four client cases took their expected skips. Coverage cleared the minimums with 13,311 / 13,458 lines, including all 1,640 policy lines. The [foreground audit](../UITests/TerminalClipboardAuditTests.swift) stopped the gate before Release. Thirty of 31 methods passed, including Check → Ask about one row. In the remaining case, Escape dismissed both prompts and both following lines were correct. After Return dismissed the second multiline paste prompt, the test typed `x` and a newline together. The expected `paste cancelled 1` never appeared. The captured accessibility tree reported shell exit 2. In the original child that meant a failed read or a line other than `x`. There was no observation between dismissal and the full line. These measurements cannot distinguish a lost key, early Return or extra bytes. The fixture used a private pasteboard containing synthetic text.

**Repeat and isolate.** The unchanged test passed after its original predecessor, Ask from a kept selection. That fixture was byte-identical to main at `0e884f9`. Preserve the original `typeText("x\n")` sequence and canonical reads, adding only diagnostic markers to classify a mismatch. Three trials at `c43a372` and nine more from an isolated copy of `256199b` passed all 48 line checks. Both used the same app and engine sources. The revised fixture reads the first key in noncanonical mode and acknowledges `x` before the test sends Return. It then requires an empty remainder and verifies the private pasteboard change count after each dismissal. A mismatch reports the step without printing input. Three runs passed all 12 dismissals. The application, timeout and default button behavior are unchanged.

**Fault controls.** In a temporary native test variant, explicitly accepting Paste or Allow Once, sending an early Return, and omitting `x` each failed at the expected observation. After restoring the cancellation test and rebuilding, both methods passed together again. In a separate child-only PTY replay, 48 clean key and Return pairs passed. The child rejected 20/20 injected faults across the four checkpoints, covering a paste, OSC 52 response, early Return, wrong key and duplicate key. These controls establish detection. The original failure remains unattributed.

### Distinguish a measurement from digits in a reference

**Debug batch 8 at `256199b`.** The [wrong-region test](../Tests/TerminalCodexDisputeTests.swift) selected exactly `sfo2|2|531`, opened a new draft and failed because the entire prompt contained `391`. The diagnostic recorded the failed substring check. It omitted the generated reference. The prior command for SFO contains `sfo|2|391`. Keep this failure separate from a transfer. The challenge remained an unsubmitted draft.

**Reproduction.** Give the two readings controlled references `MR0123ABCD` and `MRA391FFFF` through the existing ID generator. The old assertion failed even though the only `391` was in the second reference. The captured prompt contained the challenge question, Run 4 instructions, that reference and one numbered row, `sfo2|2|531`. This reproduces a false positive. The ID in the interrupted run remains unknown.

**Decision.** Retain the collision and require the exact UTF-8 bytes of the whole draft, including its literal ID. Continue checking the first reading’s Last paste, the absence of a second receipt and the recorded input. The same 24-method Debug batch passed in 35.269 s. An independent optimized [SharedExcerpt](../Sources/Policy/SharedExcerpt.swift) control varied all 4,096 triples at all six positions with fixed surrounding digits. The substring check rejected six of 24,576 correct cases. Exact equality accepted all of them and rejected all 147,456 variants that appended a result or claim, changed the evidence or question, or replaced the run or reference. The constructed cases measure detection. Their proportions do not estimate failure frequency.

### Require a key window for the Ask press

**Full suite at `592c755`.** The first nine Debug groups passed, including the disputed measurement. In batch 10 the [native mouse test](../Tests/TerminalCodexControlTests.swift) activated the window, paired with the disposable peer and opened Check. At the mouse helper's precondition the button’s window was no longer key. Stop there, before posting the next mouse event. The original 20-method batch passed unchanged in 12.001 s. Twelve more iterations of this method alone reported the same failure on iterations 6 and 11. The final Swift Testing summary alone said “passed” despite the two recorded issues and nonzero Xcode result. Check both the result bundle and the process status.

**What the process could see.** AppKit logged an inactive test process at the start of iterations 1, 7 and 12. Each pairing sheet had closed. A separate check with no test running showed recent mouse clicks and scrolling. These observations are consistent with a competing foreground action. They do not identify who or what took focus. No input text or other window content was collected. Leave the real foreground precondition in place and run with one driver.

**Release packaging.** A standalone `make build` at `592c755` passed. Both the original and the copy extracted from the local package passed strict signature verification. `scripts/package-app` and `scripts/package-symbols` preserved the executable, property list, revision stamp and DWARF bytes. Both arm64 UUIDs were `8B55CD69-257C-3C5E-A719-C9AE5826E237`. This was an ad hoc package built with the default empty feed. Nothing was installed.

### Compare Check and the transcript in Release

**Real replies at `66b5bf9`.** Two new sessions with signed-in Codex CLI 0.179.0 used the [rerun project](#live-responses-across-reruns). Each opened a fresh TUI through the native Pair command in a 720 × 482 Release test host at 40 columns. The harness verified the installed executable through `CodexInstallation.locate()`, used the [read-only trial settings](#live-responses-across-reruns) and observed only its disposable session. The app and engine sources matched the checkout. Both windows were in the background. These tests used AppKit controls and directed events, so they establish selected content, responders and actual PTY input. They cannot establish key-window behavior.

**Ordinary paste.** Five messages measured 238, 174, 47, 178 and 162 UTF-8 bytes before framing. Each paste was followed by a separate Return. The model summarized the failures and pass correctly. All three conclusions fit beside the newer shell pass. In Codex, Control-T and Page Up found the original Run 3 traceback on page 1, Run 2 on page 3, and Run 1 including the return expression on page 5. Pages 8 and 9 were identical. An upward wheel gesture on the live page and one inside the transcript each left the displayed text unchanged. Navigation contributed just Control-T and nine Page Up reports. The clipboard and unfinished shell input stayed unchanged.

**Ask, with no request for a quote in the question.** In six replies the model diagnosed the hardcoded delay, distinguished the new pass from the earlier selected output, and recognized the regression. The five reviewed messages matched their previews byte for byte (441 / 411 / 407 / 404 / 330). A 47-byte ordinary request after the pass received its own turn and no grant. The first reviewed turn contained two commands. The two failed tests had identical 565-byte output under different turn and item IDs. The recap executed nothing.

| AppKit action | Source and visible selection |
| --- | --- |
| Check the first answer and follow Next | Both supplied lines in order, then Run 1 test output at lines 3 and 9. The answer mentioned `delay = 7` inline. None of these jumps opened the source file. |
| Check the recap and follow Next twice | Run 3 line 14, Run 2 line 5, Run 1 line 14. The complete three-run comparison remained visible beside the results. The reader cached two, then three, then four reviewed turns. |
| Done, type `z`, inspect Last paste, open Check again | The left shell read `echo pending-z`. Last paste held the exact recap request. Run 3 line 14 reopened. |
| Choose the named source, Find the assertion and Ask about it | The status row established failure only. Find selected line 9, `AssertionError: 7 != 25`, with the wrapped assertion in view. This was a manual step. |
| Check the new answer | Only those 23 bytes of output were in the new draft. Codex asked which value was expected. **Your lines** showed the exact row under the new review. Done restored the CLI. |

All nine automatic visits selected the intended source and row, with zero wrong jumps. The check compared each highlighted string against the authorized command item or original selection and measured the selected glyphs. Reading a correct status row cannot establish the reason for the failure. The working shell ran a newer pass, then received only the intended partial command and `z`. The CLI received exactly six bracketed pastes and six separate Returns, excluding only [complete cursor reports](../Tests/Support/AgentSmokeWrites.swift). No clipboard changes or recording events occurred. Both private servers exited and their socket directories disappeared.

**Scope.** Plain paste already gave a useful recap. Check supplied repeatable access to the exact older execution. These trials measure neither human time savings nor model accuracy across projects. The filtered local archive `.build/shared-context-codex-trials-66b5bf9.zip` contains the synthetic prompts, reviewed replies, aliased turn and execution IDs, selected rows and a transcript comparison. Extract it and run `python3 -B audit.py` there. The [tracked fixtures](fixtures/reviewed-codex.json) replay two earlier investigations on a fresh checkout. After replacing only the random MR IDs, all ten reviewed prompts from these two Release investigations matched the tracked prompts. The replies and number of visits can differ.

### Follow both commands in the foreground

**Signed-in Codex 0.179.0, Release at `66b5bf9`.** Repeat [the same project](#recreate-the-retry-project) in a new thread. Use the [explicit questions](fixtures/reviewed-codex.json) under `requested-quotes`. AppKit had a real key window at 720 × 482 points and two live PTYs. The test sent key events to the window and used the native controls. This was an automated test in the optimized Xcode host. Codex generated all six replies. The harness waited for completion separately from the product.

| Visit | What Check selected | What the evidence supports |
| --- | --- | --- |
| 1. Check | [Run 1, tests, exit 1, line 9](images/check-reruns/release-failure.png) | `AssertionError: 7 != 25`. The wrapped assertion above it shows the expected 25. |
| 2. Next | [Run 1, `cat service/retry.py`, exit 0, line 5](images/check-reruns/release-source.png) | `return min(45, delay)`. The assignment `delay = 7` is visible one line above. The selected expression alone does not explain seven. |
| 3–5. Check the recap, then Next twice | [Run 3, line 9](images/check-reruns/release-recap.png) → Run 2, line 5 → Run 1, line 9 | Mismatch → `OK` → mismatch. The two 565-byte failures were identical. Their turn and item IDs differed. All three quotes remained visible beside the checked result. |
| 6. Reopen Check | Run 3, line 9 | The newer passing shell result stayed on the left. The unrelated 47-byte request between Runs 2 and 3 had no grant. |
| 7. Check the follow-up | [Your lines, line 1](images/check-reruns/release-row.png) | Only the 23-byte assertion error became evidence in the new draft. Asked whether this row alone established the required value, Codex replied “No. Which value was expected?” |

**7/7 exact visits, zero wrong jumps.** The test checked the grant, item, row, selected string and visible glyphs. The first reply quoted a result from each command in the requested order. The recap ran no command. Opening it loaded the answer and Run 3, then one additional reviewed turn per Next. The final question had only its own grant. Codex retained its own conversation.

**Input.** Five previews matched the saved user messages byte for byte (489 / 425 / 429 / 413 / 382 UTF-8 bytes). Each Space press produced one bracketed paste. After 540 ms, the test checked all recipient bytes and focus before sending a separate Return. Including the unrelated request, the CLI received six pastes and six Returns. There was no other user input. The probe excludes complete cursor reports. **Done** after the recap returned to the shell. Its next `z` completed `echo pending-z` without submitting it. **Last paste** reopened the 413-byte recap. The final Done returned to Codex. Clipboard changes, unsolicited application keys and activity records all stayed at zero.

**Decision.** Keep the short default and local Find. An ordinary question got a useful causal diagnosis but only the explicit request yielded a direct jump to the source command here. The selection can support just part of a claim. Use the [wrong-region exercise](shared-context-handoff.md#can-a-person-catch-the-wrong-region) to measure whether a person spots a misleading conclusion.

### Retain the intermittent failures

- At `d7ec17f` an unrelated link destination sheet opened scrolled to 39 pt instead of the top during `returnDismissesTheLinkDestinationWithoutOpeningIt`. Ten isolated repetitions of both states and the same 20-method batch passed. Keep the visible-rectangle assertion.
- At `0d18e1b` all Debug batches passed but [coverage omitted the notification list](#native-regression-checks). `66f4176` exercises the actual capability construction and checks the opt-out against the scripted peer.
- At `66f4176` all 43 Debug batches passed. One of 31 UI methods failed. In ordinary Find, the first value after typing `oo` was still `zzzz`. The unmodified split, switch and close journey passed three fresh runs. An independent test repeated the replacement 18 times in one foreground window. Each first read, private Find pasteboard and second read said `oo`. The next two shell commands went to their intended PTYs without stray characters. The first failure remains unexplained. Keep the assertion and both pane checks.
- At `2384d09` the [held Space case](#require-a-fresh-press-to-insert) failed in both split directions. `237cf45` fixes this reproducible pre-confirmation paste and runs the test with real activation.
- At `237cf45` the forward [alternate-screen search](../Tests/TerminalSharedFindTests.swift) once returned no selection at the initial wide size, before narrowing. It never selected `ID42`. With diagnostic logging, 40 repetitions in each direction passed with inactive windows, 40 each with foreground activation and eight more each in the original 12-method group. The test now waits for the last word of the table, checks the private Find pasteboard write and pane focus, and requires the exact wide offset as well as the narrow one immediately on Find. Twelve more repetitions per direction and three repeats of the entire group passed. The cause of the one empty selection remains unknown.

### Check the actual label backing

**Baseline for command results at `233739c`.** The foreground delayed-reply audit caught a contrast failure on **Line 2** after switching back from Last paste. Two clean reruns reproduced it. A crop from a screenshot gave 8.32∶1, which missed the weaker rendering on a 1× backing. In the 720 × 482 point host, draw the label inside its real parent under Aqua and Dark Aqua at both scales. Measure **Line 2** and **Lines 16–18** and keep the range, width and full highlighted glyph checks. The [native checks](../Tests/TerminalDraftCompactTests.swift) now include that test. `9225552` changes just the checking label to medium weight.

| Backing | Regular, Line 2 | Medium, Line 2 | Medium, Lines 16–18 |
| --- | ---: | ---: | ---: |
| Light 1× | 4.4946 | 7.51 | 7.32 |
| Light 2× | 8.36 | 10.71 | 10.71 |
| Dark 1× | 7.79 | 9.42 | 9.20 |
| Dark 2× | 8.74 | 11.55 | 11.55 |

The medium label passed 24 focused native tests and three fresh foreground repeats (40.341, 39.727 and 41.022 s, each crop 10.78∶1). A separate full run stopped when the drag fixture lost its key window before release. The complete 20-method batch passed three fresh repeats. Keep the key-window assertion.

The next full `make check` passed on the unlocked desktop. Debug passed 1,034 methods plus the four expected client skips in 41 hosts. Coverage was 11,645 / 11,764 (98.99%) with all 1,374 policy lines covered. Both Moon Prism configurations passed with 99.41% line coverage. The 30 foreground tests took 449.550 s. The optimized prototype passed 264 methods and ordinary Release 67. The prototype bundle passed strict signature verification with matching symbols. The separate 25 hosted accessibility checks and 15 real-client methods across ten scripted hosts passed at `9225552`. The same earlier policy had 182 tests and 247 killed mutations. Local evidence is in `.build/shared-context-evidence-233739c.zip`. These totals precede the Codex result implementation.

### Earlier baseline

**Unlocked desktop at `0f721b5`.** `make check` passed with Xcode 27.3. The prototype app and dSYM had matching UUIDs. That app passed strict signature verification with its own bundle ID and no update feed. The ordinary Release build, both startup probes and notification activation passed. Neither app was installed. See [the input observations](#stop-at-the-first-unexpected-byte) for the two unresolved historical reports.

| Check | Outcome |
| --- | --- |
| Swift and source rules | No format, lint or build warnings. All 31 source checks and 224 script tests passed. |
| Moon Prism | 201 tests per configuration in Debug and Release. Line coverage was 2,508 / 2,523 (99.41%). |
| Debug | 1,028 methods passed in 41 hosts. Four real-client methods used their normal skips. First-party coverage was 11,566 / 11,686 lines (98.97%), including all 1,345 policy lines. All 151 files met their minimums. |
| Foreground | All 30 XCUITests passed in 443.241 seconds, including the [active editor check](#audit-an-edited-question). These used AppKit and macOS Accessibility. No VoiceOver speech was evaluated. |
| Optimized | 260 prototype methods in 12 hosts and 67 ordinary Release methods in three hosts passed. |
| Separate policy and hosted checks | 180 policy tests and [241 of 241 mutations](#exercise-drag-cancellation-in-both-runners) passed with the same policy sources. All 25 hosted accessibility methods passed at `9e32730`. |
| Separate loopback runs at `9e32730` | 15 methods passed in ten hosts. The nine [two-turn tests](#answer-the-request-for-one-fact) used real Codex 0.173.0 and Claude Code 2.1.337. The remaining six covered Codex and OpenCode 2.4.6 status. All replies were scripted. |

**Foreground details.** The [Ask from Keep check](../UITests/TerminalSharingAuditTests.swift) passed in 9.746 s. The keyboard Review → Insert → separate Return journey took 15.949 s. The delayed reply, redraw and focus return took 40.142 s. Tabbing from the question to both prompt inspections took 15.480 s. Window restoration, 40-column rendering, the next key after a modified click, two clipboard orderings and the full long paste all passed. Times are test durations, including setup.

**Repeat the client checks.** Follow the [pinned setup](development.md#agent-smoke-tests). Use fresh shells. Run both `make test-codex` and `make test-claude` with both `TEST_RUNNER_MOON_RABBIT_KEEP_EVIDENCE=1` and `TEST_RUNNER_MOON_RABBIT_LIVE_RERUN=1`. Run all three clients with neither flag, only Codex with the first flag, both clients with just the second, then both clients with both flags again. The first flag chooses a passage from Keep while the live selection contains a private marker. The second keeps Codex’s source pane open during the delayed reply. Claude’s source stays open in every group. With both jobs open at 720 × 482, Check retained 20 rows in all three Codex visits and 18 in all four Claude visits. With the source pane closed, the Codex comparison used the sidebar at 1108 × 482 and retained 26 rows in both visits. No credentials or independent answers were used in this set.

**How to count.** A parameterized method counts once. Builds exercise overlapping tests. Never sum the columns as distinct scenarios. Use `scripts/partition_tests.py` and check the selections against each Xcode result using `scripts/check_test_results.py`. Merge the Debug coverage archives with `xcrun xccov merge`, then check the exported JSON against the Git source list with `scripts/check_coverage.py`. Use the full run for foreground results. The pinned CI toolchain 26.6 and a human pass with speech and an IME candidate window remain separate checks.

**Earlier offscreen comparison.** At `9e32730` while the desktop was locked, 1,011 Debug methods passed across 40 hosts with the same four skips and 98.83% line coverage (11,549 / 11,686). The optimized hosts passed 247 prototype and 62 Release methods. That run omitted 16 Debug, 11 prototype and three Release foreground methods and the entire UI suite. The unlocked run above included those methods. The [previous unlocked trial](#foreground-checks-after-unlocking) describes an older revision.

### Keep closed references retired

**After the first unlocked run.** A close removes the only stored evidence for an address. The same printed ID can remain in another pane’s transcript. In a copy of `0f721b5` the choice of the eight random hex digits was made controllable. Leave the original open-draft check and click handling unchanged. Use the native [citation lifetime tests](../Tests/TerminalCitationLifetimeTests.swift).

- Issue `MR0000ABCD` for `Café 🐇`. Offer the same candidate, then `MRFFFFFFFF`, for `retry later`. With the first draft open the second received `MRFFFFFFFF`. Close the first before opening the second and the old `MR0000ABCD:1` opened `retry later`. This forces a collision. It is not a frequency estimate.
- In a separate test let the app choose ordinary random IDs. Leave `echo private-` in zsh, close the draft, then ⌘-click its reference in the other pane. Verify both PTYs before typing. The click sent nothing. The next `x` reached the recipient instead of zsh both with and without another open draft. Both children were disposable.

**`037865b`.** Reserve the ten-character IDs for the lifetime of the application’s reading manager. A closed ID has no reading. On a failed ⌘-click, restore the preceding typing pane for a known ID and request an accessibility announcement. Keep an unknown ID on the ordinary terminal path. No draft text or terminal position is needed for this check. Nothing is persisted.

The focused Debug run passed 11 methods in 5.065 s. Both forced cases issued `MRFFFFFFFF` for the second passage. After closure the old ID resolved to nothing. Both click cases left the right child empty and completed `echo private-x` on the left. The private pasteboard stayed unchanged. The unknown-ID control focused the clicked pane normally. Valid pairs, split references, pending-frame replacement, native Copy and the next key after a successful Check all passed. The tests measure focus and bytes. A person still needs to check speech.

### Distinguish a run label from a random reference

**December 26 CST.** In the first unlocked Debug run of `a626be4` the compact assertion and two-tab-group restoration tests passed. [Ask from a kept selection](../Tests/TerminalKeptQuestionTests.swift) then failed because the prompt contained `R18`. The stored excerpt matched the expected R17 line exactly. The assertion excluded `private` and searched the whole prompt for the three-character rerun label. The test result did not record the ID.

**Control.** With the project's `SharedExcerpt.swift` compiled using `swiftc -O`, vary the first two hex digits of `MR007FECA0` from `00` to `FF`. Use both the R17 Unicode line without a question and the [kept assertion](../Tests/TerminalKeptReviewTests.swift) with its question. The old test rejected the correct prompt containing `MR187FECA0` in both cases. This reproduces the failure without any extra terminal output. It does not recover the particular ID from the failed test.

**Decision at `bd33c5d`.** The [new check](../Tests/Support/KeptQuestion.swift) constructs the full single-line prompt independently with the actual ID in its citation example. Require literal UTF-8 equality before further input. All 512 correct controls passed. Appending the R18 line, prepending or appending a private neighbor, and replacing R17 with R18 failed equality in all 2,048 controls. Both native tests passed in both variants, including the ordinary quote comparison. No implementation or ID format changed.

### Order the clipboard request and process change

The next unlocked Debug run (`bd33c5d`) stopped in `prismAdvancesWhileClipboardConsentIsPending`. One wait required both a sheet and the replacement reader’s marker. That timeout did not identify which was missing. The child was free to call `exec` after six bytes of automatic cursor reply, even if AppKit had yet to consider the clipboard request. A stale request must never be presented to the new program.

At `e4ea8f1`, use [the same raw child](../Tests/PrismClipboardTests.swift), a private pasteboard and a separate file gate. It validates the six cursor bytes itself. No extra keystrokes release it.

| Controlled order | Required state before any subsequent edit |
| --- | --- |
| [Exec wins](../Tests/PrismClipboardDeliveryTests.swift) | Hold the main actor through the cursor reply and replacement. After all callbacks, no sheet, unchanged board and exactly one six-byte reply. |
| The sheet wins | Observe the cursor reply and sheet separately, then release the reader. Require a new process image with the same foreground job. Choose **Allow Once**. The write count and six bytes stay unchanged. The replacement receives just the two new `j` keystrokes. |

Both orders, including the original early replacement check, passed in seven fresh Debug hosts. The new orders also run in both optimized builds. This demonstrates the race in the old test’s assumptions. It cannot retrospectively identify which condition caused the timeout. No change to session behavior or permission checks.

### Audit an edited question

The first foreground **Ask from Keep** journey at `bd33c5d` reported a parent-child mismatch while typing. The UI runner could not resolve that AX element. The rest of that suite was interrupted to clear the desktop for an independent check. Exclude the partial suite from the pass count.

**Control on macOS 27.3.1.** In an isolated copy of `bd33c5d`, use one titled `NSWindow`, a standard `NSTextField` and an `NSButton` that calls `makeFirstResponder(nil)`. Audit `.parentChild` before clicking the field, after typing `Why?` and after pressing the button. Only the active editor reported a mismatch. The same comparison in the real kept-text draft reported it while typing and passed immediately after Escape, with both windows still present.

**`0f721b5`.** Share [the question check](../UITests/TerminalDraftChoiceAuditTests.swift) with [Ask from Keep](../UITests/TerminalSharingAuditTests.swift). During editing, require exactly one named, hittable field in the draft’s window, the expected value and all automated checks except the transient parent-child relationship. After Escape, require the value again and run the entire audit, including parent-child, on the same open draft. The two foreground checks passed in 9.564 and 14.752 s. This isolates AppKit’s shared field editor. It leaves actual VoiceOver speech to a human.

### Reopen three repeated turns in a paired test window

**Disposable comparison only.** The [independent Codex experiment](codex-runs.md) tested a native one-turn visit and a separate three-turn terminal replay. Combine them in an isolated test copy of `0f721b5`. The regular app has no server connection, thread lookup, command reader or result menu. This is a test of turn identity and input preservation. The local model supplied scripted replies.

![Turn 1 still shows the original assertion at line 11. The current shell and Codex comparison say both tests now pass.](images/codex-runs/repeated.png)

*Optimized prototype test host, 720 × 482 pt outer frame. Recorded after opening 3, 1, 2 and 1. The left shell retains `echo pending-`. Each test has an isolated home, a private pasteboard and two disposable PTYs.*

1. Start the real Codex 0.179.0 app server on a private user-owned Unix socket in a new directory. Use a fresh configuration, no real credentials, a loopback Responses fixture, read-only command execution and no notification helper. Disable server notifications on the separate observer connection. Verify zero loaded threads, launch the TUI against that socket, then bind the sole fresh thread before any draft. Never discover a user's existing sessions. In this CLI the new thread cannot list turns before the first user message. The first completed boundary must have just one turn and no older page.
2. Select only `Cache duration should be 60 seconds.` and `Are both tests passing?`. Use [the same question three times](codex-runs.md#repeat-the-decisive-test), the same draft and the same reference. Each preview must match its own submitted user message and the previous one, byte for byte. The shell starts at 30. After the first failure, change it to 60, rerun independently on the left and leave a command unfinished. The two later commands in Codex pass.
3. Before each repeat verify the same predecessor. The loopback fixture provides a controlled cue for a completion check. Retrieve at most two headers with `itemsView=notLoaded`. Require one completed successor to the pinned turn. A pending, missing or ambiguous boundary ends the association. Do not use a title or the position of a turn in a later list. All three completions are identified before the observer requests any result body.
4. Open **Last paste**. Create a second, unsent question about the new `OK` and return to the left shell. Use a test-only AppKit menu action to choose turn 3, then 1, 2 and 1. On first access require a single complete bounded page for the chosen turn, one exact user message, one completed or failed command with consistent exit code and working directory, and a final reply. Recheck the pair, recipient, original draft and invoking view before displaying. Freeze by pair generation, thread, turn and command item ID. Select only a unique literal line in that result.
5. Require the selected characters and both end glyphs, the latest live comparison and the independent shell result in view. Alternate Escape and **Done**. Require the pending question, unchanged pasteboard, no extra window or user writes, and `z` reaching the original shell. Delay one more visit across disconnect. Reject the late result and clear the cache.

| Observation | Debug | Optimized prototype |
| --- | ---: | ---: |
| Three separately reviewed pastes and Returns | 3 × 302 bytes + 12 framing bytes each, then one CR each | Same |
| Commands visited in order 3, 1, 2, 1 | Exit 0, 1, 0, 1 | Exit 0, 1, 0, 1 |
| Entire saved outputs | 206, 635, 206, 635 bytes | Same |
| Visible line | 7, 11, 7, 11 | 7, 11, 7, 11 |
| Test duration including fixtures | 6.916 s | 7.196 s |

Both successful results were byte-identical in both trials. Each host made three item requests. The fourth visit reused the first failure. In the optimized run, five header responses were 527–933 bytes each. The three requested item responses were 2,015, 2,442 and 1,988 bytes. Those pages included other content from the selected turn. The explicitly controlled observer saw no unsolicited output. The CLI still used its own model connection, including a separate title request. Neither the model nor its history is isolated from its own previous turns.

**Controls.** In a separate real TUI run, refuse two executions with opposite results, no execution, one extra typed character before Return and a skipped turn. Another 55 negative cases on synthetic bootstrap data and captured synthetic pages covered changed recipients, partial results, unsafe text, duplicate events and late delivery. A false claim beside the exact assertion still resolved to exit 1. A repeated or partial quote earned no automatic highlight. A 16 KiB output fit exactly, one more byte failed. A real 67,345-byte socket message hit a 65,536-byte receive limit before JSON decoding and nothing was saved. Enabling experimental deferral omitted the passing body but still returned the 635-byte failure. The production app has no such connection.

**What changed during measurement.** A help hint varied with the available width. Wait for the TUI and paste mode instead. Attach the writer trace before starting the child. One early run passed its selection checks while the TUI was still repainting. In the two final runs, the last scripted answer compared both runs. Wait for that comparison after layout and measure the actual glyphs. The check on disconnect covers a stale cached delivery. It does not exercise every transport cancellation.

**Decision.** Keep this out of the default app. The fixture controlled the completion cue and used a test-only menu. Independent submission of identical text is indistinguishable from submission of the reviewed paste. An item response can include unrelated content in that turn. A general comparison still needs consent, resource limits, actual completion cues, a session replacement test, a usable keyboard path, speech and a human comparison with the CLI transcript and Keep. [Several commands](multiple-commands.md) require a different test. A single complete command is the only supported case in this fixture.

## Choose and verify the recipient

| Checkpoint | Evidence | Decision and limits |
| --- | --- | --- |
| `bc82fa7` · Debug | 157 policy checks and 57 focused checks passed. Replacing a foreground job by exec, including a reused process group, expired the offer. Editing and reverting could not recover an earlier revision. | Keep a generation watch separate from a short-lived input target. Ordinary input between reviews must leave the chosen pane usable. |
| `f8b1357` · Debug | 14 checks including native rendering and hosted tests passed in 6.817 s. Tests exercise right and lower splits, native menu routing, change, disconnect, pane retirement, resize, failure order and a consumed button. Claude Code 2.1.337 passed in 2.873 s and both Codex 0.173.0 tests passed in 2.794 s with loopback responses. | Keep the receiving CLI visible for confirmation. The initial narrow resize left focus in a hidden terminal. The panel now collapses before that can happen. A stale button never becomes a second send. |
| `f8b1357` · optimized prototype | 95 focused checks passed in three fresh hosts (46, 42, 7). Median rebuild vs prefix-only edit in ms was 0.415 vs 0.328 at 3 lines, 1.030 vs 0.417 at 1,000 and 3.904 vs 0.434 at 10,000. All preview bytes matched. | Keep the incremental edit. Expanding the preview to 168 points everywhere grew a standalone window by an unintended 58 points in a native test. Restrict the larger preferred height to pane review. |

Reproduce the prompt measurement by setting `TEST_RUNNER_MOON_RABBIT_MEASURE_PREVIEW=1` for `sharingExpandedPreviewTracksEditsInADockedDraft()` in an optimized Release test host. Alternate order, discard three warm-ups and take the median of 15 pairs. The timer includes text update and host layout. It excludes physical typing and display latency.

## Follow the claim

At `00e4b06`, 13 focused Debug tests passed in 2.658 s. On the same two-line fixture the existing ⇧⌘R route and the contextual button each required selecting the token and performing one action. Only the button displayed the line number before activation. ⌘-click remained one modifier gesture, without preselection. All three selected the saved lines. This is a comparison of operations in a controlled host. Task time, discoverability and comprehension by people remain unmeasured.

- A drag kept **Ask** until selection completed. Native Copy retained the token, and Ask remained available in Edit. Short soft-wrapped references worked, oversized and disjoint selections were ineligible. A closed reading, changed selection and resize round trip could not reuse an earlier offer.
- A zero-length selection for the fourth line announced **Showing line 4** to the injected announcement sink. The native Copy Reference button copied the explicit `:4` until the selection genuinely changed. Returning the caret there manually restored the bare ID.
- Escape returned to the invoking pane even after the original window closed and the retained reading detached. The fixture explicitly cleared the invoking responder before Escape. Arrival of a reference alone made no selection.

## Count the entire paste before offering it

`cf790d1` uses a neutral **Question** heading, literal numbered output and a request for one missing fact. With the same ID and question the two-line prompt was 183 UTF-8 bytes before and 185 after, 197 with framing. The 220,000-byte alternating `x` and LF case became 1,099,051 framed bytes. It exceeds the 1,048,576-byte writer budget. Precompute numbering alongside LF offsets, then add the prefix and the actual framing cost. Keep Copy available and the draft intact.

- Debug passed 163 policy checks, 19 focused tests and 221 Python tooling tests. The AppKit field editor crossed the limit and moved back one byte. Both paired Review and the manual menu withheld oversized insertion. Explicit Copy retained every byte. The policy suite checks both sides and equality with the actual paste implementation, including a multi-byte question, blank lines and trailing spaces.
- Claude Code accepted the inert `!` question in a collapsed eight-line paste. Codex accepted the `/` question while the explicit Plan command was already present. The loopback models required the exact evidence. This covers two client versions in these modes, without inferring handling of other punctuation by other programs.
- The first Codex reply test observed an empty range. Polling first for a current presentation, then checking the token and evidence revision before acting, passed. One additional early run failed before separate logs were retained. Four consecutive fresh runs then passed both tests (2.688, 2.703, 2.699, 2.640 s). The cause of that extra failure is unresolved. Keep each run's log separate. A controlled identical redraw now proves an ineligible Show action cannot create a draft during a pending presentation.

### Keep numbering predictable at digit boundaries

An injected fault at `b077f48` inverted the digit-width check in [SharedExcerpt](../Sources/Policy/SharedExcerpt.swift). In one mutation run the resulting process crashed before the runner could record activation. The gate reported an integrity warning. This was a deliberate fault in a test copy. An optimized probe of the old expression, with an overflow check added for observation, found the first wrong count at two lines and a would-be overflow at 19 under that inversion.

`0bc73f9` derives the next threshold from the observed line count. With the inversion the probe finished and exposed all twelve wrong counts after line one. Without the fault both versions matched the actual UTF-8 length at 1, 2, 9, 10, 11, 18, 19, 20, 99, 100, 101, 10,000 and 110,001 empty lines. The [policy checks](../Tests/Policy/SharedDraftTests.swift) also exercise formatted content. Two clean runs detected all 241 mutations. After the compact reading change all 182 policy tests passed and caught all 245 mutations with zero integrity warnings.

## Inspect the submitted version after a rerun

- At `901b55e`, 114 focused Debug checks passed in three fresh hosts (46 in 9.123 s, 42 in 20.698 s, 26 in 2.120 s). With room for a sidecar the unpaired 720 × 482 point window expanded to 1108 × 482. Removing the extra heading preserved the grid and live revision. A hosted accessibility check caught the system symbol name “Forward” on the disclosure. A specific **Exact prompt** label fixed it. The 24 focused interface checks passed.
- The second deliberate insertion can repeat the first one byte for byte. Two identical typed keys in an occupied composer survived. Changes of native tab, a sheet and even a cancelled composition expired earlier review. **Last queued** stayed byte-identical across a later edit. Showing history disabled review. Copy continued to refer to the current draft.
- At `6034d9e`, the gated foreground reader recorded exactly one framed paste and only then a separately typed Return. Run B replaced the output while A's reply was held. Arrival left B's field editor focused. Following A's line 2 highlighted “retry later” and left B's “retry succeeded” local. Both split directions passed. The first run logged an AppKit constraint conflict restoring A's open preview in B's smaller frame. Reserving space before attaching A cleared the warning. The rerun passed all seven focused checks in 3.304 s.

## Foreground checks after unlocking

At `6034d9e` on the unlocked desktop, all four selected Debug checks passed in 2.052 s. `approvedQuitReopensTwoTabGroupsAndOneStandaloneWindow()`, previously blocked on a key window, passed in 1.030 s. The secure keyboard entry test observed the actual key window across native tabs. The other two exercised focus shortcuts and invalidation on a round trip to a different tab. No application timeout or window rule changed.

The MoonRabbitAccessibility scheme passed five foreground XCUITests in 74.304 s. These exercised Ask, disclosure, Copy, Show line, Escape and keyboard reveal (21.891 s), Find and return to live (16.772 s), Needs Input (7.925 s), Switch Pane (16.715 s) and a terminal before and after splitting (11.001 s). These are automated audits of synthetic windows. A person using VoiceOver still needs to check spoken order, clarity and recovery.

## Compare the actual split at the same size

AppKit rendered the same three synthetic lines, pending Git command and two live children at `6034d9e` and `438b3da`. The linked revised views are the same fixtures rerun at `28ae72b` with the revised question typography and draft hint. The first revision remains in Git. Set `TEST_RUNNER_MOON_RABBIT_DRAFT_RENDERS` to an existing absolute directory when running `pairedControlsRetainContrastAndVisibleHitTargets()`. The test writes images of the native window and checks hit testing, accessible names and rendered button contrast.

| Appearance | Before | Revised | Observed |
| --- | --- | --- | --- |
| Light, 1060 × 772 pt | [Original](images/shared-context/before-light.png) | [Simplified](images/shared-context/paired-light.png) | The selection count and destination share one row. The paired editor uses 306 instead of 402 points. |
| Dark, 1060 × 772 pt | [Original](images/shared-context/before-dark.png) | [Simplified](images/shared-context/paired-dark.png) | One filled Review button. Secondary actions moved into the selection and destination menus. The question appears above the fold. |
| Light, 712 × 450 pt | [Original](images/shared-context/before-narrow.png) | [Simplified](images/shared-context/paired-narrow.png) | The sample question fits on one line. There is room for two more. The live receiving prompt remains on screen. |

The first revision passed 25 Debug checks but the narrow render still hid the recipient. The 450-point frame left 418 below the title bar. Reserving 112 points for the live job instead of 144 kept at least five rows at the fixture font. The native test now checks the actual terminal rows, visible view and prompt. Thirteen focused checks passed in 7.952 s, including selection actions, wrap shortcut isolation, a menu retained across a recipient change and paired review in both directions.

The new foreground `testPairedDraftAfterRedrawReturnsToTheInvokingPane` dragged across exactly two lines and selected the receiving job via Window. A raw foreground reader independently validated the entire bracketed paste, then waited for a separately typed Return. After run B, clicking **Show line 2** reopened A. **Last queued** matched the inspected prompt despite an edit. Escape and further typing completed two distinct partial commands. The isolated pasteboard stayed unchanged. Three accessibility audits passed. The first 32.275 s run also reported three Auto Layout conflicts closing **Exact prompt**. Updating the stack's constraints before shrinking the pane resolved them on the 31.906 s rerun. No warnings were waived.

## Separate a current draft from the evidence for an answer

The standalone trial supplied three useful counterexamples under ordinary foreground use. On a 720 × 482 point split, opening **Exact prompt** during confirmation hid the prompt and left the old ready message. With A's HTTP 429 answer and a second HTTP 201 selection, **Show Evidence** reopened B. A precise citation correctly selected A, but including parentheses and a full stop left the contextual button at Ask. These were real usability failures even though no unintended bytes left the app.

| Change | Result | Decision |
| --- | --- | --- |
| `63509a4` | A new 720 × 482 AppKit test reproduced the hidden preview in 0.491 s. With inspection taking focus before resize, all 26 focused checks passed in 14.985 s. The foreground sequence reviewed, opened the prompt, confirmed the old button was gone, then reviewed afresh. It passed in 34.969 s. | Explicit inspection wins over an earlier approval. Show the text and say review is needed. A passive resize still keeps a focused terminal visible. |
| `00300fd` | 18 checks in 9.088 s. With B current, **Show Draft** reopened B and the collapsed row displayed B's question. **Show line 2** followed A. Selecting `(MR7A31BFC0:2).` kept all punctuation for Copy and matched the same line as ⌘-click. | Accept one balanced wrapper and a sentence mark only around a whole reference. No substring search. A double-click selecting only the ID means the excerpt. A tooltip describes ⌘-click. |
| `4d35b31` | 27 checks passed in 16.173 s. The upload case ([current render](images/shared-context/checking-first-upload.png)) then passed in 1.266 s. Both default-size splits passed the delayed two-run check in 2.841 s. Two unfinished shell commands were completed in the same process, including repeated keys. | In paired review, check in 152 points using the original saved selection. Keep the live reply beside it when space permits. Make the exact queued bytes one action from the receipt. Keep editing deliberate. |
| `a5da929` | 15 focused checks in 11.046 s. **Choose Pane** worked in both orientations and appeared or retired as the split changed. The foreground choice test passed in 13.873 s. Choosing preserved the text, restored the original frame and sent zero bytes. | Keep Copy primary while unpaired. Reuse the same destination menu in the existing sidebar. No target inference. |

During compact checking, a first attempt compared the desired height with the collapsed bar. This missed a larger hidden editor. Comparing it with the actual sidebar and updating the hidden rows' constraints first resolved the conflicts. One foreground run also missed the initial pointer drag before Ask. The same binary passed in 31.676 s on retry, and the next build passed in 30.787 s. The cause of that delay is unknown. The first chooser audit reported a parent mismatch while AppKit's field editor was attached. As with Find, the test asserts the named field and its value while typing, runs the full hierarchy audit on the same draft after Escape and repeats the full audit after the move. The three stages passed. No user preference was changed.

A separate standalone loopback trial reported by the reviewer used Claude Code 2.1.337 and Codex 0.179.0. Both carried a 237-byte two-line upload prompt once with no surrounding, unfinished or later-run markers. After normalizing the local ID the shared bodies matched. Claude displayed a collapsed paste and added a client reminder and wrapper. The reviewer supplied the reply after capture. This comparison supports transport and navigation only. It is separate from the pinned automation below.

## Make the keyboard path explicit

At `7535187`, the foreground MoonRabbitAccessibility suite passed the four draft journeys in 86.578 s. The initial default-keyboard trial had left the question selected on Return. A new foreground check also failed to open Exact prompt after three Tabs. Direct accessibility activation of the unbordered controls declined in the hosted test. The buttons now handle focus locally and route accessibility activation through the same action as a click. A detached or hidden button declines the press.

| Starting point | Action and result |
| --- | --- |
| Unpaired selection | Copy is still primary. Return in the question wrote nothing. Tab focused Copy and ⇧Tab returned to the same question. With terminal focus, the raw PTY received Tab and Space as bytes 9 and 32. |
| Paired question | Return started review. A second Return sent nothing. Escape preserved the question. Tab then Space on Review offered a fresh confirmation. Space on Insert admitted one bracketed paste. A separate CLI Return submitted it. This foreground test passed in 18.347 s. |
| Paired question after an edit | Tab reached Review, Copy, Exact prompt and Last queued in order. Space opened each requested version. The queued bytes still matched the exact prompt before editing. This foreground test passed in 18.608 s. |

The four foreground journeys also included choosing from inside an unpaired draft (16.113 s) and the delayed answer with real mouse selection and Escape (33.510 s). Eleven focused Debug tests passed in 7.289 s, including both split directions. The native field editor kept marked text through attempted review or copy. A cancelled marked composition in the receiving terminal still expired approval. These tests exercise input clients and accessible controls. Spoken VoiceOver output and physical IME candidate selection still need a person.

### Require a fresh press to insert

At `2384d09` the full Debug suite caught a write from a repeated Space event in both split directions. The same [test](../Tests/TerminalDraftKeyboardTests.swift) had passed before. A background window can ignore the simulated key. Activate the test application, require the window to be key and verify that **Insert Draft** is the actual first responder. Post the matching key-up for AppKit and deliver a Space key-down with `isARepeat` set. Check the writer before any deliberate confirmation.

On that build, both controlled recipients went from zero writes to one. In each case all 177 recorded bytes exactly matched the framed draft without Return. Focus had already returned to the recipient. This is distinct from the [earlier one-byte observation](#stop-at-the-first-unexpected-byte). No live agent or account was involved.

Consume a repeating Space at the focused Insert button before AppKit can track a confirmation. With the same probes the writer reported zero bytes and focus stayed on Insert in both directions. Check the raw file, clipboard and writer again after pending callbacks. The [Codex regression](../Tests/TerminalCodexNavigationTests.swift) also requires the asynchronous turn check to finish, zero pastes on repeat, exactly one on a fresh Space and a separate CLI Return before a turn can be checked. Five repetitions each of both tests, ordinary unpaired typing and **Next** during the delayed read passed together in 20.092 s. Keep both confirmation paths in the optimized selection.

## Hold a real client's answer across a rerun

At `e3e7724`, [both clients](../Tests/Support/AgentSharedSelection.swift) used a real split, a synthetic zsh, **Ask**, **Exact prompt**, **Review Draft** and one confirmed paste. The user question begins with `!` for Claude and `/` for Codex to exercise the neutral heading. Each shared body was 186 UTF-8 bytes, 198 with delimiters. The exact body equals the displayed preview in each case. The surrounding client interactions differ. The captures used temporary profiles, private pasteboards and loopback services.

A first Codex attempt failed on a count of PTY writes. A temporary trace confined to the fixture identified two cursor-position responses during layout (`ESC [ 18 ; 9 R` and `ESC [ 8 ; 9 R`). Another such reply followed insertion. The [test-only writer](../Tests/Support/AgentSmokeWrites.swift) now observes synthetic submissions in memory from Ask until the paste is visible. It excludes only whole cursor-position reports. An extra character, Return, bracket marker or incomplete sequence fails. There was no user input on the recipient before Insert, then one exact framed paste, including after a second press on the old control. The raw reader still checks every byte without exclusions. No app logging changed.

| Client and first passing Debug run | Independent checks |
| --- | --- |
| Claude Code 2.1.337, 3.850 s | Displayed `[Pasted text #1 +7 lines]` and remained idle until a separate Return. The fixture required the matching paste wrapper and both lines. The first shell completed its private command, reran, and kept another command pending. Release in an inactive native tab did not select it. Needs Input returned to the right pane. After checking A, the original shell completed its second partial command. |
| Codex 0.173.0, login project 2.654 s, both smokes 4.325 s | The original Plan command remained. The test appended its own separate multiline paste and a final period. No request arrived before Return. The service paused after one request. B stayed local while A's original pane closed. A new sibling kept its own partial command and exact bytes across Needs Input, the response, Show line and Escape. Codex returned to the login shell. |

[Run B](../Tests/Support/SharingRerun.swift) changed only the second observation to `retry succeeded`. A's edited question, B's question, adjacent sentinels and unfinished commands were forbidden in [both loopback requests](../scripts/shared_evidence.py), including auxiliary text blocks. The scripts also reject repeated numbered lines. Each client displayed both of A's citations, an explicit statement of uncertainty and a request for the timeout line. **Show line 2** highlighted `retry later` and **Last queued** matched the original text despite the edit. Escape returned to the invoking CLI, and closing A retired its ID.

**What this establishes.** Both clients carried the bounded evidence and displayed an answer that could be checked. The fixture supplied each claim, abstention and follow-up. Correct use of the evidence by an independently responding model and first-use comprehension by a person remain separate tests. The [handoff](shared-context-handoff.md#recommendation-test) describes how to score them.

## Repeat at the initial size

At `4eb3a2f`, the CLI fixture uses 720 × 482 points instead of 1240 × 720. Expanded inspection may temporarily cover the CLI. At confirmation the code must expose that same pane, focus it for a mouse review and keep the confirmation bar outside the terminal's frame. The first small run passed for both clients. Three fresh repetitions also passed, with no retries. Claude Code took 3.869, 3.657 and 3.532 s. The Codex login project took 2.397, 2.499 and 2.683 s. These durations include setup, scripted delays and shell exit. They cannot predict human decision time.

Repeat with `make test-claude` and `make test-codex` using the [pinned client instructions](development.md#agent-smoke-tests). In this checkout the binary overrides were `$PWD/.build/tools/claude-moon-rabbit-smoke` and `$PWD/.build/tools/codex-aarch64-apple-darwin`. Run one Xcode action per derived-data directory at a time.

### Forty-column renderer check

The [before image](images/shared-context/columns-before.png) reproduces the reported last-cell clipping in the right pane with two native tabs. On the default 13-point font, the terminal had 327 points for 40 columns. The leading ⏺ measured at 8.19 points but drew in a 19-point fallback. The final letter shifted by 10.81 points and its available width fell to 2.78. Selection, accessibility and Copy retained the letter. Forcing the text face fixed the width but added 3.25 points of leading per affected row. That would move the cursor off the grid.

At `7949be7`, [the same window](images/shared-context/columns-after.png) fits a one-cell color fallback to its assigned advance. The last letter matches the ASCII control, the row remains 16 points high, and the selection and private pasteboard preserve the original string. Ten focused Debug checks passed in 0.765 s. Repeated symbols reached the final cell of the bottom row at 9, 13, 18, 24 and 32 points. Explicit text and emoji variants, combining marks, joined emoji and a CJK character kept their scalars and column positions. This change is in AppKit rendering only. Neither Moon Prism's widths nor terminal input changed. Reproduce using `textPresentationSymbolLeavesTheFortiethCellVisible()` and the render variable above.

## Return after inspecting the prompt

At `c19224b` a native test caught Escape losing the invoking window after the original source closed. The reader now remembers a weak destination while focus stays inside the citation and its prompt. Fourteen focused Debug checks passed in 10.040 s. At `1bad50d` another 13 checks passed in 6.949 s, including Tab to disclosure, Done, Escape and responder-chain cancellation. They rechecked the pending paste after each exit.

At `3333196` the foreground test created B with Find while A's answer was delayed. After the answer, typing a final question mark edited B. **Show Draft** reopened B. Selecting the punctuated citation and pressing **Show line 2** opened A, and **Last queued** matched the original despite the edit. Escape from inside the prompt returned to the CLI. Both private commands finished, the pasteboard stayed unchanged and the native accessibility audits passed. This version took 43.627 s.

## Independent upload answer

A separate reviewer ran signed-in Codex CLI 0.179.0 with real AppKit controls, a private pasteboard, zsh and Codex PTYs in the **optimized prototype Xcode test host**. All inputs were synthetic, in disposable directories. The reviewer compared the resulting conversation user messages with the exact previews. This does not measure the provider's full network traffic. The reported trials used several production source snapshots. They are independent of the pinned, scripted smoke tests. Claude Code 2.1.337 had no active login. Independent Claude answer quality remains unverified.

**First series.** Seven explicit submissions matched their previews byte for byte (four at 237 bytes, then 236, 289 and 271). All seven replies used the saved ID. The first two trials used `e3e7724` with a work-in-progress glyph change. The final five used the sources at `1bad50d`. The four identical diagnosis questions asked why the upload stopped and whether it waited long enough. All four distinguished the requested delay from the unknown actual duration and asked for the missing interval. Two sessions ended while the CLI was waiting for an answer.

| Criterion | First diagnosis answer |
| --- | --- |
| Observation | Correctly identified HTTP 429 and the requested 30-second delay. |
| Citation | Used A's actual local ID and lines 1–2 in square brackets. |
| Uncertainty | Distinguished the requested duration from the unknown elapsed time. |
| Follow-up | Asked how many seconds elapsed before the next upload attempt. |

The first answer met all four criteria. A separate factual question about the requested delay produced “30 seconds” with both lines cited. Adding “Cite only the line that states it.” produced the same answer with line 2 alone. One pair is insufficient to recommend lengthening every prompt. A conditional tool request yielded a plain-text answer. Keep the current CLI-independent text and evaluate citation precision separately.

**Navigation failed during that series.** B's unsent question kept focus, but six visible rows showed only the CLI footer. **Show Terminal** exposed a genuine waiting question. A timer advanced from 1m45 to 1m46 in the supplied captures. Those values are timer readings, not model latency. On a later reproduction, 550 ms between selecting the reference and pressing Show advanced the displayed and live revisions from 1320 to 1355. The reference was still there but the selection and button were gone. An immediate retry worked. A settled answer stayed at revision 538 over the same interval. Another range was broken by the client after its hyphen, with an LF and two spaces before the second number. The complete selection offered Ask at 60 columns.

### Live Codex retest

**Transport.** The subsequent series spanned the initial repaint change, `59a4a26` and compact UI changes through 20:33:13 local time on December 25. In eight conversations, ten explicitly submitted drafts matched all ten conversation messages. All ten replies named the right saved ID. Two conversations each included two separately approved drafts. Three sessions ended with a question pending. One attempted insertion in an inactive host did not leave the composer. These are counts of submitted messages and matching references. The UI observations below include failures.

- **Repaint.** After widening to join a split token, the selection survived 34 updates in 550 ms (789 → 823). With the literal continuation rule at 49 columns, the complete split selection survived 34 updates (1028 → 1062) and the first activation opened A's 57 characters. A viewport string check for a single unbroken token was invalid here. The saved selection and native display were the relevant evidence.
- **Visible claim.** At 152 points Check displaced the start of a sentence qualifying the answer. At 104 points the 720 × 482 split left 20 CLI rows instead of 17. The requested delay, uncertainty, citation and pending question fit. Check worked through 36 updates in 550 ms. Inspecting and closing the original 330-byte prompt left focus in the evidence and sent no bytes. The reviewer saw a chevron alone on one visit and a truncated line range on another. These captures predate the shortened Prompt control.
- **One missing fact.** Twice, after inspecting the claim and returning to the CLI, the reviewer used Codex's own ⇧← interaction and entered only `12 seconds`. Both answers correctly identified a conditional 18-second shortfall if that header applied to the first attempt. Both left the cause of stopping after two attempts open. The 201, adjacent markers and unfinished command stayed private. These two short replies were separate from the ten shared drafts.
- **Separate second approval.** On the first two-turn trial (271 and 205 bytes), leaving A required the picker to return to B. On the final trial (274 and 205 bytes), both replies used an en dash. The full ranges selected 57 and 51 characters respectively, including the newline in each. Escape from A restored B directly under Show Draft. In the foreground, Return started review, Space inserted and a separate Return submitted B. ⇧⌘R checked B's recovery and Done returned to Codex. Two pastes and two Returns were the four deliberate CLI writes. An earlier harness selection stopped at the first line number and is excluded from full-range results.

These small trials support keeping one ordinary question and an explicit paste. They do not estimate model accuracy or human success rates. The reviewer supplied traces and screenshots in the local review worktree. No account data, conversation files or raw signed-in captures are checked into this branch.

### First-use and return paths

A third, separate series used an optimized copy of `59a4a26` with the compact footer and pending-draft changes, captured around 20:36 CST. This snapshot predates the pairing-focus, receipt and ⌘-click return changes. The reviewer excluded two preliminary attempts, one with a second synthetic window overlapping the receiving app and one with an incomplete mouse gesture. The clean reruns used exclusive foreground access.

| Trial | Transport and answer | Navigation |
| --- | --- | --- |
| Two turns in one conversation | Both messages matched the 236- and 205-byte previews. Codex identified the requested 30 seconds in A, then the successful first attempt with HTTP 201 in the separately approved B. The previous turn remained available to Codex. | At 720 × 482 the first and second checks both fit **Lines 1–2** at 57.5 points and **Prompt** at 58.5, with the accessible name **Exact prompt**. This held after inspecting the previous paste. Escape restored the pending B and Show Draft opened it directly. |
| Optional question | The 185-byte question-free message matched exactly. Codex identified rate limiting and suggested waiting at least 30 seconds. The excerpt cannot establish the client's retry policy. | A ⌘-click on the bracketed citation from the left shell checked the right 57 characters on the first attempt. |
| Direct check from the shell | The fresh 236-byte question matched. The answer correctly cited the new selection for 30 seconds. | Again the first ⌘-click worked without selecting or focusing the CLI first. Escape left focus in Codex even though typing had started in the shell. |

This series counts four approved drafts across three sessions. All four messages excluded the markers and all replies used the right ID. The same runs exposed three problems. Choosing a pane moved focus into the excerpt. The closed draft chooser repeated the question and ID during editing. A completed response could appear beneath two labels reading **Paste queued** and **Last queued**. Preserve the question-free route and judge the refinements with isolated tests on each PTY. The underlying records are the reviewer's `simplification-review/review.md` and synthetic traces.

## Checking while the terminal repaints

At `59a4a26` the [controlled repaint cases](../Tests/TerminalCitationRepaintTests.swift) reproduced the disappearing selection. The initial fix passed seven checks in 2.752 s. A complete reference broken by Codex still failed. After adding the literal ASCII continuation, 35 checks passed in 7.445 s. A subsequent 36-test render run covered both 40 and 60 columns in 10.976 s.

- Preserve a resolved, single selection only while its exact UTF-8 text stays at the same native coordinates. Inspect just those coordinates. A replacement by another valid citation and a later restoration of the first text invalidate the old action. A pending frame, lost reading or changed pane also declines. Ordinary selection still clears on output. **Show in Terminal** still requires its original revision.
- Moon Prism soft wraps and a client-inserted newline have separate tests. The latter accepts only a hyphen followed by LF and two ASCII spaces before the last line number. A lone prefix ending in a hyphen fails. A single U+2013 en dash between valid line numbers also resolves. An explicit selection keeps its original punctuation and dash for Copy. **Copy Reference** uses the canonical ASCII token.
- The 104-point check passed 40 focused tests in 22.577 s. The first en dash and pending-question restoration cases failed. After the fixes, 42 checks passed in 24.344 s and then 46 in 25.434 s. The [upload exercise](../Tests/TerminalDraftCheckTests.swift) now changes the footer 35 times each at 40, 49 and 60 columns. The tests inspect the frozen characters, first activation, prompt, focus, available rows and the still-local question.
- [Two explicit approvals](../Tests/TerminalDraftVisitTests.swift) exercise the 57- and 51-character uploads, a separate Return for each paste, ⇧← and `12 seconds` in the controlled recipient, then the rest of the unfinished command in zsh. The first combined run passed six tests in 7.402 s, including the startup fixture. This tests input routing. The controlled recipient does not reason about the follow-up.

### Foreground isolation and pairing

A first foreground rerun clicked Show Terminal in the reviewer's overlapping disposable window at 20:37:11 CST. Exclude that attempt. Run a single foreground driver at a time, including live trials. After the other windows closed, four XCUITests passed in 93.782 s. These covered the 35-update late answer (42.711 s), choosing a pane then typing and pressing Return without refocusing (16.608 s), keyboard review and explicit insertion (17.176 s), and Tab to the two prompt versions. The press that overlapped another window gives no evidence of an app focus failure.

The [native choice test](../Tests/TerminalDraftChoiceTests.swift) first failed all three editor cases and both split directions with focus outside the editor. After preserving the active field's UTF-16 range, the blank question, middle caret and selected character beside an emoji all accepted the next key at the right position. The source terminal kept focus when pairing began there. The three focused tests passed in 1.620 s. In a separate run five checks in 7.078 s covered repeated Space across review. The second activation still required a distinct action.

## First activation during a pending frame

The live reviewer ran the same missing-interval scenario on two optimized prototype snapshots. These were targeted presses while waiting for a real Codex reply, with the same native selection held across each retry. Each trial starts with one paste and one explicit Return. They measure activation under a specific timing condition, not how often it occurs.

| Sources and time (CST) | Shown / live at first press | Result | Settled control |
| --- | --- | --- | --- |
| `e0076bf5b4d8` source manifest, 20:50:41 | 712/713, 890/891, 1026/1027 | 0/3. Retrying without reselecting at 717/717, 893/893 and 1029/1029 opened all three. | Passed at 955/955. |
| `9dcedacb632a` source manifest, 20:59:02 | 730/731, 905/906, 1031/1032 | 3/3 on the first press. All 57 characters selected. | Passed at 969/969. |

The manifest prefixes identify copies of the working tree, not git commits. The first ordinary miss was 675/677 after 550 ms. Before and after the targeted presses, the receiving pane had only the two deliberate writes. In both timed trials, the reviewer's separate ⇧← → `12 seconds` → Return let Codex distinguish the actual wait from the requested 30. B remained private. See the reviewer's `focus-and-simplicity/review.md` and `events-G.txt` / `events-H.txt` for these timings.

`7a49be6` preserves a verified selection through one pending presentation on activation only. Menu validation stays passive. A selection begun while the display was already behind must first see a current frame. After the draw, recheck the live revision, watch identity, exact range, literal bytes, pane and open reading. Never queue a delayed action or retry a write. ⌘-click checks the whole word at the original coordinates. A changed, moved or erased token fails. The ordinary path for file links remains separate.

The [pending-frame test](../Tests/TerminalCitationRepaintTests.swift) reproduced the miss with two unpainted updates. With the change, 16 optimized checks passed in 15.764 s. The [⌘-click comparison](../Tests/TerminalCitationClickTests.swift) initially navigated in all three replacement cases. After revalidating the pointer target, 22 Debug checks passed in 18.177 s, including the two-turn keyboard route with a pending update, actual window mouse dispatch, clipped paths, marked text and both PTYs. A one-character input after Escape went only to the pane that had been typing. In three analogous live cross-pane trials the character appeared only in the unfinished shell command. Done after viewing Prompt returned there too. Starting in the recipient returned there.

At `55f1e90` the closed chooser shows **Draft 2 of 2** in the native title and accessibility value. The menu retains a short question or excerpt with the ID last. **Last paste** has one meaning across the collapsed receipt, prompt history and compact check. **Paste queued** clears after two seconds, even with no submission. Only the status label changes. The live trial confirmed one paste with the same inspection button before and after the timeout. Independent question-field trials restored a blank editor, a caret at 15 and a one-character selection at 15. All three paired without a write.

## Select during intake

**Question.** What happens if the timer already advanced before selection? In a two-turn Codex smoke run the first press for `(ID:2).` failed with frame 243 displayed and 246 at selection. A [controlled AppKit reproduction](../Tests/TerminalPendingCitationTests.swift) injected two events before setting the native selection. On the earlier build the timer case failed. Moving, replacing and reprinting the same address in place all correctly refused.

**Decision at `f67b291`.** On explicit activation compare the selected physical rows across one draw. Offsets from paint locate them without reading any neighboring text. Moon Prism compares dimensions, joins and shared immutable cell storage while both observations are alive. A selection begun behind intake can therefore survive activity elsewhere. Keep the existing exact range, byte, owner and current revision checks. A stale offer never searches for the same text elsewhere. Checking a menu stays passive. The [engine tests](../Packages/MoonPrism/Tests/MoonPrismTests/LiveViewportRowTests.swift) exercise the conservative comparison. The pending range tests also rewrite just the second row of a soft wrap or a client-inserted break.

**Separate motion.** One of eight subsequent Codex trials still lost its selection before the second Check. A diagnostic run caught a genuine move even after the complete concluding sentence appeared. The same 15 UTF-16 units were at offset 297 in frame 232 while working and 270 in frame 236 on completion. This shows why following a moved address would be unsafe. It cannot establish what happened in every previous miss. The [two-turn smoke](../Tests/Support/AgentClarification.swift) waits for completion and a stable observed position before selecting once. It checks all three statements beside the saved line. That timing rule belongs only to the fixture. The app neither reads the reply nor retries a press.

**Results.** Ten selected Debug tests passed. Moon Prism passed 197 tests in both configurations, 2,487 / 2,502 lines covered. All 15 smoke tests passed across ten fresh native hosts. Codex and Claude Code used scripted loopback replies for direct and kept passages, including a second typed fact, live source and closed-source cases. OpenCode covered status only. These checks used offscreen controls. They establish neither model accuracy nor foreground speech.

## Keep the claim and proof in view

At 720 × 482 the collapsed receipt leaves 24 rows in the right pane. With the original 104-point Check above the terminal, shrinking that grid to 20 pushed the upper claim and its qualifier off screen. A short reply near the bottom still fit. The [two-length fixture](../Tests/TerminalDraftViewportTests.swift) reproduced this before the change. A first trial kept the top and overlapped the lower rows. Even disjoint frames needed explicit clipping to stop the next row painting into the inset.

| Native capture | Result |
| --- | --- |
| [Before opening Check](images/shared-context/claim-long-before.png) → [old layout](images/shared-context/claim-clipped.png) | Three claim lines disappear. The reference alone is insufficient. |
| [High reference](images/shared-context/claim-long-check.png) | `c3b7945` shows the upper 20 complete rows and the frozen 57 characters below. The PTY still has 24 rows. The lower rows, including the input prompt, reappear before the terminal takes focus. |
| [Lower reference](images/shared-context/claim-short-check.png) | The check stays above the terminal. The claim, citation, follow-up and composer all fit. |

The position comes from the first rectangle of the selected token or clicked word. No reply text is copied into the draft. With one row of scrollback, opening and closing **Prompt** kept both the offset and grid size. Leaving Check restored the original frame, focus and draft. The receiving job recorded only the approved paste, the explicit Return and the later test key. The left shell completed its unfinished command with both repeated keys.

**Check the measurement.** The [signed-in comparison](shared-context-research.md#does-ask-beat-ordinary-paste) reported a correct selection with a clipped last line. In a controlled replay, [all three lines fit](images/shared-context/suite-native.png). Asking the same reading for `layoutManager` switched it from TextKit 2 to TextKit 1. Its scroll origin stayed at 251 points while the text shifted. [The same highlighted selection then lost the 401](images/shared-context/suite-measurement-switch.png). This reproduces a measurement side effect. It does not establish what a person saw before that probe. Use `textLayoutManager.enumerateTextSegments` and the enclosing scroll view's `documentVisibleRect`. An accessibility range, a candidate rectangle or the outer view's `visibleRect` alone can overstate visibility.

- [Foreground range checks](../Tests/TerminalDraftRangeTests.swift) used a key window, real shell and raw reader with controlled display updates. At 1220 × 760 both end glyphs of 16–18, 27 and 16–17 fit. The assertions run immediately and after draining callbacks, including reverse order and a different 500 response in the left pane. A 15-line selection and a whole excerpt genuinely lost their starts. Revealing the start after layout fixed both and allowed scrolling to the last selected glyph.
- [Four reruns](../Tests/TerminalDraftRecoveryTests.swift) put 120 new lines in the left shell. At 1220 × 448 the original request had left both grids. ⌘-click showed [line 17, 25 seconds](images/shared-context/burst-17.png) and [line 24, 7 seconds](images/shared-context/burst-24.png) beside the answer. The newer request was 5 seconds. Bare `line 17` stayed ordinary text. Escape returned to the unfinished shell, which alone received the next `z`.
- At `c3b7945`, 21 focused native Debug tests took 17.995 s and 169 policy tests took 0.394 s. Lint passed. Extend the optimized selection in `scripts/check` when adding cases. The captures use only synthetic text. Set `TEST_RUNNER_MOON_RABBIT_DRAFT_RENDERS` to an existing absolute directory for the native test run to reproduce them.

## Limit the draft and inspect the last paste

`5d0f904` keeps the existing prompt bytes and scopes the privacy hint to the draft. In the [independent trial](#first-activation-during-a-pending-frame), all nine submissions matched their previews. Codex also invoked `ls -A` in the empty test directory. The CLI controls its own history, tools and permissions. The visible hint names the two inputs. Its tooltip and accessibility help describe the added instructions, reference, numbering and the CLI's existing access. [The user guide](development.md) separates the transfer from what the client can do.

| Native check | Evidence |
| --- | --- |
| [Paired light](images/shared-context/paired-light.png), [dark](images/shared-context/paired-dark.png) and [narrow](images/shared-context/paired-narrow.png) | The first light render peaked at 4.38∶1 in the hint, with no pixels at 4.5∶1. The darker foreground reached 5.83∶1, with 2,528 of 16,762 pixels meeting 4.5∶1. Dark reached 7.15∶1 with 3,383 qualifying pixels. The existing 1% ink requirement was unchanged. The static text, help and visible bounds are checked separately. |
| [Editing B](images/shared-context/editing-second-upload.png) → [showing the terminal](images/shared-context/pending-second-upload.png) → [checking A across a hard break](images/shared-context/checking-wrapped-40.png) | Only the explicit reference opens the old 429. The unsent 201 question is still labeled as a draft beside the answer. |
| [Wrapped question before](images/shared-context/wrapped-question-before.png) → [after](images/shared-context/wrapped-question.png) | At 720 × 482 the last glyph extended to y = 175 in a 168-point scroll view. Distributing the spare space around eleven whole 15-point rows brought it to y = 166. The panel stays at 104 points collapsed and 272 expanded. |

The [last-paste test](../Tests/TerminalDraftReviewTests.swift) checks a single bracketed 250-byte body against a real child before and after inspection. No Return or surrounding marker was included. The test uses actual TextKit 2 segments and the clip view for the first and both numbered lines. Opening the disclosure and switching between a previous paste and the current draft now set the complete immutable text. Replacing only the prefix during a version switch had triggered `NSTextLayoutManagerBreakOnNilContentManager` in the keyboard test. Neither configuration logged it on the rerun.

[Editing the visible question](../Tests/TerminalSharingPreviewTests.swift) still updates only the prefix. In an optimized Release test host, set `TEST_RUNNER_MOON_RABBIT_MEASURE_PREVIEW=1`. Each sample alternates full rebuild and incremental order, discards three warm-up pairs, takes the median of 15 pairs and checks byte identity after each edit. In the 30-test run the rebuild and incremental times were 0.728 and 0.604 ms at three lines, 2.175 and 0.933 ms at 1,000, and 8.193 and 1.139 ms at 10,000. These include layout in the test host. They do not measure a key-to-display latency.

**Results.** All 30 focused tests passed in Debug (25.341 s) and optimized prototype (23.388 s), including the claim, both citation orders, real child input, pairing, editing and keyboard return. All 25 hosted accessibility checks and 169 policy tests passed. Lint passed. The [on-device wording experiment](shared-context-research.md#which-instruction-helps-an-agent-cite-the-right-line) is separate from client tests and from the human evaluation.

## Check the expected and received status together

The [independent 40-column retest](shared-context-research.md#compact-windows-with-real-replies) used TextKit 2 throughout. It confirmed a real miss at 720 × 482, separate from the earlier wide-window measurement. Lines 16–18 of a 30-line build wrapped to six rows. The checking panel opened on the first selected line. The last line ended in `expected 403` below the clip. A newer run at left said 500. The long question also showed only two complete lines while editing and an ellipsis during review.

| Synthetic AppKit capture | Before | `28ae72b` |
| --- | --- | --- |
| Question and review | [84 points needed in 48](images/shared-context/compact-confirmation-before.png) | [Editing](images/shared-context/compact-question.png) and [confirmation](images/shared-context/compact-confirmation.png) both show the complete question in three lines. |
| Saved assertion | [116 points needed in 102](images/shared-context/compact-16-18-before.png) | [Six rows in 100 of 108 points](images/shared-context/compact-16-18.png), [line 27](images/shared-context/compact-27.png), then the full assertion again. The answer stayed visible throughout. |

- The [native check](../Tests/TerminalDraftCompactTests.swift) measures the field's cell in the available width. It requires the complete question while editing and after Return, before any write. A 15-point semibold field holds three 19-point rows. For longer questions the field can still truncate at rest. **Exact prompt** remains available.
- Separate original log lines with two points. Leave a wrapped continuation adjacent to its source line. The first adjustment alone still clipped a glyph by one point on a repeat visit. Reducing the top and bottom margins recovered another six points at unchanged Check height. We kept the same space for the live client.
- The 31-test Debug run passed in 25.724 s. The 40-column test measures both ends immediately and again after pending callbacks, then verifies the focus destination and next key. One subsequent run reported an unexpected byte in its child recording. Track byte admission separately from glyph visibility.
- [Two fresh signed-in Codex sessions](shared-context-research.md#compact-windows-with-real-replies) checked this revision independently. All seven visits fit, including the 720 → 900 → 1220 → 720 width sweep. The 119-character question was visible at confirmation. The 157-character question needed full prompt inspection.

### A short citation can leave out the decisive line

At 40 columns, select **16–17** instead of **16–18** in the same frozen 30-line log. Both cited lines fit but neither contains the status codes. The first part of line 18 said `got 401,`. Its wrapped continuation `expected 403` was outside the clip, even though there was room for both parts. The current shell printed `got 500`. [Before](images/shared-context/wrapped-neighbor-before.png) · [After](images/shared-context/wrapped-neighbor.png)

`4fb68aa` leaves the highlight on the exact citation. TextKit can split spare space between two partial paragraphs. Inspect only those edge fragments in the frozen reading. When both are outside the cited range, center the complete paragraphs together with the next one if it fits, otherwise the preceding one if it fits. Never displace a complete paragraph. No resize, inspection of live output or new input.

- In a disposable AppKit test at 720 × 482 pt the sequence was 16–17, 27, 16–17, 27, 18, 27, 16, 27, 17–18, 16–18. With a 108 pt clip the two visits to 16–17 moved from y = 477 and 481 to 497 and 499. Both visits now show the complete 16–18. The captures above show the second visit in each build. The ID changes between launches.
- The [native regression](../Tests/TerminalDraftCompactTests.swift) visits 16–17, 27, 16–17, 16–18, 27, 16–18. Check the first and last glyphs, exact selected text through accessibility, the claim and token, then Escape. Verify the original bytes at the recipient before typing `z` in the shell and again afterward. All 15 focused native checks passed in 7.731 s. At `4fb68aa` geometry tests covered exact fits, either edge already complete, centering and neither fit. The next test exposed a limitation of that approach.

### Keep the assertion above a failure

[The independent comparison](check-reruns.md) found the reverse case. A Python traceback needs the expression **above** the mismatch. Replay its three lines in a 30-line frozen excerpt. The ordinary app receives only the person’s selection. It has no command or conversation access.

![A passing rerun and an unfinished command on the left. Above the cited failure on the right, both the wrapped expression and marker are visible beside the earlier answer.](images/shared-context/compact-traceback.png)

In a disposable 720 × 482 AppKit window visit 18, 27, 18, 27, 16, 27, 17–18, 27, 16–18, 18. On each visit to line 18 count a success only when the expression on 16, the marker on 17 and the mismatch on 18 all fit inside the 108 pt reading. The last visit follows a visit to the entire block.

| Placement | First | After 27 | After 16–18 |
| --- | --- | --- | --- |
| Two clipped edges, `4fb68aa` | Miss | Miss | Fit |
| Same after settling the text viewport | Miss | Miss | Fit |
| Measure neighboring lines up to an empty line | Miss | Fit | Fit |
| Settle the viewport and measure neighboring lines | Fit | Fit | Fit |

**Decision at `3b87ef0`.** Replace the two-edge rule with [at most five candidate ranges](../Sources/Policy/SharedExcerpt.swift), using the existing LF offsets. Try one line on each side, then two on one side, then a single neighbor. Stop at an empty line. In the [frozen AppKit view](../Sources/TerminalReadingWrap.swift) settle TextKit’s viewport once, compare the first and last available fragments with the clip and center only if needed. The citation wins when context cannot fit. No text from outside the saved excerpt is involved. The ten earlier 401/403 visits retained the same complete lines.

**Native checks.** [The two regression cases](../Tests/TerminalDraftCompactTests.swift) both return from line 27, check the reply and selected glyphs, verify no new input or pasteboard change, type `z` into the waiting shell and reopen the shorter reference for Copy. The first draft of the test asked AppKit for a generic export to an undeclared pasteboard and received `false`. Exercise the actual reading’s Copy action against the fixture’s private board. Both Copy and accessibility returned only the cited text. A rerun fixture that replaced only the numbers produced an ambiguous status. Require the whole passing summary and `OK`. The final Debug selection passed all 18 methods in 12.067 s. All 182 policy tests and 247 mutations passed, with zero integrity warnings.

## Keep the next key in the typing pane

In the [independent compact comparison](shared-context-research.md#compact-windows-with-real-replies) 15 of 18 distinct addresses opened and kept the entire answer visible. Three misses put the caret in the receiving pane. In a controlled replay the next `z` (122) went to the raw recipient. No test key was sent to the live Codex session.

`cd65e68` handles two extra printed forms only during an explicit ⌘-click. The existing single-selection path stays separate. The [policy](../Sources/Policy/SharedReferenceClick.swift) decides whether the print form needs an adjacent word. [Prism's view adapter](../Sources/Prism/PrismReferenceClick.swift) requires the literal separator and an unclipped neighbor. The application resolves addresses against open readings. No scan of a reply or guess about the most recent run.

| Trigger | Expected result in the [native test](../Tests/TerminalCitationClickTests.swift) |
| --- | --- |
| Range ending in a hyphen, then LF, two spaces and digits | Clicking either half leaves the shell focused. No portion navigates. Explicitly selecting both offers **Show lines**. The printed whitespace survives selection and ordinary Copy. |
| `(MR7A31BFC0:1, MR7A31BFC0:1-2).` with the fixture's ID | Require both addresses to resolve, open only the clicked member and return to the earlier pane on Escape. Reject either invalid neighbor. |
| Second address replaced by another valid address before display | The first still looks identical. Cancel the entire gesture. An unrelated update with the same pair still works. |

Before the change, all eight initial focus and pair cases failed, and changing the partner alone later exposed the same focus bug. The final targeted Debug selection passed all eight test functions in 5.396 s, including both pending-frame cases and the synthetic shell's next character. The independent reviewer replayed the two actual Codex print forms at 720 × 482 with disposable recipients. Both half-clicks left the shell focused. Each printed address in the pair opened, and `z` landed in the shell only. A simultaneous stress run in the implementation checkout was interrupted and excluded. Use the isolated native regressions for counts.

**Transport.** On this layout, four consecutive trials per pinned real client passed against the scripted loopback. Claude Code 2.1.337 took 3.705, 3.402, 3.262 and 3.368 s. The two Codex 0.173.0 tests took 3.747, 4.028, 3.535 and 3.497 s per pair. These exercise the [delayed-answer flow](#hold-a-real-clients-answer-across-a-rerun). No credentials, model comparison or independent Claude response were involved.

## Stop at the first unexpected byte

### Identify unexpected input without recording it

**Observed on December 26.** At `f9a769f` the optimized check stopped in the eighth sharing batch. The two [compact cases](../Tests/TerminalDraftCompactTests.swift) failed before choosing a pane and the [marked-text case](../Tests/TerminalDraftInputTests.swift) failed after declining that choice. The recipient reported one write where zero was required. With a diagnostic assertion, six fresh runs of the full 20-method batch passed. The next failed in both compact cases after insertion and before the separate Return. In 12 repetitions of the three cases, three first failures had one completed byte before pane choice. The values varied and included Delete. Six more failed the pre-Return write count and one timed out waiting for the shell rerun. None of these jobs was an agent. The raw reader in a Bash job prints its ready marker, enables bracketed paste and records incoming bytes. It requests no terminal replies.

**Controlled reproduction.** A scratch Debug host posted one synthetic `q` to AppKit with the receiving terminal as first responder in the key window. The event went through `NSApplication.sendEvent`, `TerminalWindow.sendEvent`, `PrismTerminalView.keyDown`, the input context and `PrismViewComposition.insertText`. The same foreground window can receive keys during startup and immediately after Insert. A typed key at either point is legitimate input to that terminal.

| Synthetic key delivered | Allow that event through | Reject it at the fixture boundary |
| --- | --- | --- |
| On reader readiness, before the first focus switch | All three tests stopped at one write and one recorded byte | All three stopped on the queued event with zero writes and zero bytes |
| Immediately after Insert, before Return | Both stopped at two writes. The full reviewed prefixes of 1,926 and 1,748 bytes were followed by one byte each | Both stopped on the event with one write and exactly 1,926 and 1,748 bytes respectively |

An initial monitor reported an issue directly from the AppKit callback. Swift Testing assigned it to an unknown test and Xcode returned success. [`87f5e97`](../Tests/Support/SelectionFixture.swift) counts interruptions on the main actor and asserts on the owning test task at checkpoints and teardown. Each negative batch now exits 65 and names the affected tests. Only the fixture’s own window is protected. The test drives its keyboard events directly through the window or menu. The application queue remains open for button releases. The installed terminal has no such filter. The raw checks retain byte equality, count writes before and after callbacks and report the exact matching prefix without logging the unexpected text.

**Positive control.** [The native test](../Tests/TerminalDraftInputTests.swift) expects exactly two rejected synthetic keys, one before pairing and one after Insert. It then types the same key directly into the focused recipient and requires exactly one copy after the reviewed paste. The control and all three original tests passed twelve repetitions each in one Debug host. A separate ten-method run in 12.403 s covered both split directions, marked text, a full writer, a replay with multiple commands and choosing between similar command names.

**Repeat on the unified host.** Follow `test_release` in [scripts/check](../scripts/check) with a separate derived data folder. Use its isolated bundle ID, coverage disabled and Release optimization. For `test-without-building` add `-test-iterations 12` and select the following methods in `MoonRabbitTests/TerminalWindowTests`.

- `aQueuedKeyCannotReachTheFixtureBeforeChoiceOrReturn()`
- `aWrappedAssertionAndItsClaimFitTogetherAtFortyColumns()`
- `checkingAFailureKeepsTheExpressionAboveTheMarkerVisible()`
- `choosingAPaneDoesNotCommitMarkedQuestionText()`

Count every repetition marker as well as the first start. The summary reports four methods. For the original group take the 20 methods from `aPendingFrameMustPreserveTheOtherPrintedAddress` through `keptViewportJoinsWrappedRowsInScrolledHistory` at `66b5bf9`, excluding the new `aQueuedKeyCannotReachTheFixtureBeforeChoiceOrReturn` control. The current Release partition can change when a method is added. Use GitHub Quality for the complete run. See [local check selection](development.md#when-a-test-needs-the-desktop).

**Limit.** This reproduces both failure shapes. The original runs lack an event trace. A mechanism for the extra byte does not identify the source of the earlier event. Keep both checkpoints and the original raw-file checks. Any new recipient mismatch with a clean event count blocks integration. Keep the older foreground-job observation separate.

### Earlier reader and writer controls

One Debug run of [the 40-column case](../Tests/TerminalDraftCompactTests.swift) after a series of mouse gestures recorded 1,927 bytes where the reviewed paste including the brackets required 1,926. The test continued and observed 1,928 after the separate Return. The earlier assertion reported lengths without the differing byte or its position. We cannot infer that the extra byte was a Return, explain its origin or claim it was fixed.

`7c5a8fe` strengthened [the first write check](../Tests/Support/LongDraft.swift). Freeze the approved prompt before pressing Insert. Require byte equality with the saved receipt, one write and the exact child recording after callbacks. On mismatch fail before sending Return and report the first differing offset. Keep the synthetic inputs in the fixture and keep real user text out of diagnostics.

- 50 repetitions matched in 12 fresh Debug hosts. Run the incomplete and paired click cases followed by `aWrappedAssertionAndItsClaimFitTogetherAtFortyColumns` with `-test-iterations` of 3, 4 and 5 and `-test-repetition-relaunch-enabled YES`. Swift Testing repeated the test within each host too. The logs contain 9, 16 and 25 starts. A separate interrupted run is excluded.
- In scratch PTYs, write one 1,926-byte synthetic paste. Compare a zsh one-byte reader and `cat` with and without a resize, 80 times each. Repeat under a foreground Bash job with a resize delayed 0–4.95 ms, 250 times per reader. All 820 recordings matched. These isolate the reader and resize, without exercising the app's gesture or writer.

A separate full Debug run stopped in `unsafePasteApprovalDoesNotFollowANewForegroundJob`. The legacy SwiftTerm session fixture printed `foreground-received:<>` instead of `foreground-received:<kept-input>`. There was no stale approval text on screen. The old assertion could not identify the cause. Both job-change tests passed in nine isolated reruns before any change. `75d6023` now [requires](../Tests/TerminalForegroundTargetTests.swift) exactly one write before the new input, no early answer, then exactly two writes totaling 17 bytes and the expected answer. Twelve further paired runs passed with the stricter checks. Keep both incidents open for a first-failure trace. Their relationship is unknown.

On December 26, `aa668dd` tightened this check again. [The raw reader](../Tests/Support/RawTerminalInput.swift) stops at the first mismatch and reports the first differing offset and received byte. Freeze the exact preview before review, check the local writer count as well as the raw child before sending Return, and compare [the receipt](../Tests/Support/LongDraft.swift) with that same preview. Both [pinned clients](../Tests/Support/AgentSharedSelection.swift) passed the version from Keep through the scripted loopback (Codex 4.442 s for two tests, Claude Code 2.793 s for one). An unreproduced observation remains open.

**App and reader control, December 26 CST.** In ten fresh Debug test hosts, repeat the 30-line [compact question](../Tests/TerminalDraftCompactTests.swift) 20 times each. Use the test delegate’s `keyForCommands` for offscreen command routing. Start at 1220 × 760, choose the right pane, shrink to 720 × 482 and require 40 columns. Return in the question starts review. Press the native Insert button through accessibility. Record the child bytes after pending callbacks and again 8 ms later. Only then type Return in the recipient.

| Raw foreground reader under Bash job control | Leave at 40 columns | Resize to 922 × 526 after pressing Insert |
| --- | --- | --- |
| zsh `read -r -k 1` from the compact test | 50/50 exact | 50/50 exact |
| Same setup, replacing the loop with `exec /bin/cat >&3` | 50/50 exact | 50/50 exact |

For each reader, request the resize after 0 to 4,800 µs in 200 µs steps, twice per delay. These are requested delays on the main actor. The actual arrival of a resize relative to a kernel write was unmeasured. Every attempt had one 1,926-byte framed write, then two totaling 1,927 with the final CR, matching the raw file at each check. This scratch run used `c47872f` plus the first separator fix, before the final attributed-run change in `28ab876`. It leaves the unexplained byte open. The foreground mouse sequence was absent.

### Hold the recipient at the writer limit

**What can the old recording establish?** The original Debug result at 22:07:08 CST on December 25 contains only counts and no media. The neighboring independent test traces end at 22:03:44 and start at 22:10:50. They give us no evidence of simultaneous automation at the failure. Preserve the first mismatch, including its offset, before giving the recipient another key.

**`9e32730`, December 26.** [The controlled split](../Tests/TerminalDraftLimitTests.swift) holds a real raw reader behind a file gate after enabling bracketed paste. Start a partial command in the other zsh. Activate the native Review and Insert controls. Wait for pending callbacks. Check that the recipient has one submission in progress, zero completed bytes and no second insertion available. Reusing the button must fail. Finish the shell command with `xx` and Return before releasing the reader.

| Input admitted before the reader started | Raw recording required before the recipient’s Return |
| --- | --- |
| 1,048,576 bytes including both brackets | One submission identical to the entire reviewed paste |
| 1,048,574 bytes followed by two separate `y` key events | One paste followed by both keys in one pending write, totaling 1,048,576 bytes |

Then switch back, enter `zz`, check the raw file again, and only then type the recipient’s own Return. Its last byte must be 13. Verify the other shell’s input and private pasteboard again. The first Debug run and six fresh Debug hosts passed both cases each. The optimized prototype host passed both cases in 0.842 s. These checks exercise backpressure and ordering with a test-selected window. They leave the earlier unexplained byte open. At the exact limit the recipient’s own keys are tested after drain, when the writer can accept input again.

## Follow a selection through Find, Copy, Keep and Ask

On December 25, `dbef8e6` combined the experiment and mainline through `0e884f9`. In the [two-PTY fixture](../Tests/Support/EvidenceSplit.swift) a raw controlled child emits the page, and a second child records every incoming byte in its private working directory. Find and Copy use separate private pasteboards. Read the selection immediately and after queued callbacks. Require agreement from the visible row and range, accessibility, Copy, reading capture, actual Keep Selection and title-bar Ask. Opening any of these must write zero recipient bytes.

| Case | Integrated baseline | Follow-up |
| --- | --- | --- |
| [Separate ranges](../Tests/TerminalSharedPassageTests.swift) at `{0,5}` and `{31,6}`, across the unsuccessful A and successful B | The title-bar button and both Edit commands created the misleading `run A` and `exit 0` draft. | `1647d22` and `75d6023` refused those three, the shortcut and the context menu with **Select One Passage**. Dismissal preserved selection and focus. Copy joined the original ranges. The continuous two-line control still opened a resolvable `:1-2`. |
| [Alternate page](../Tests/TerminalSharedFindTests.swift), 1220 → 924 → 1220 points | Find Next and Previous chose `ID42` at UTF-16 offset 54 for `ID17` at 10. Both wrong selections persisted all the way into the draft. | `7c3f216` returned `ID17` at 10 in both directions. Widening restored `RUNNING`. |
| Intake accepted `tick` before Find, draw pending | Find Next and Previous for `FAIL` both chose `PASS` through Keep and Ask. Quiet and paint-before-Find controls passed in both directions. | `47d85b8` and `974a1ee` chose `FAIL one` in every paired control. See [Find during output](#find-during-output). |
| [Compact recovery](../Tests/TerminalDraftRecoveryTests.swift) after 120 newer lines | Full Debug batch 25 and the integrated host both missed a complete reference followed by a comma. It was classified as the start of a pair. | `adc2017` recognizes a closed parenthesis before the comma. The standalone recovery and all four pair cases passed together, along with 176 policy tests. |

**Moon Prism projection.** Before the fix [the public test](../Packages/MoonPrism/Tests/MoonPrismTests/LiveClippedTextTests.swift) failed on both text and unused width for a tab gap and a clipped wide glyph. The change follows the MP-10 research trial in `terminal-engine-notes/research/interaction-value`. It removes only trailing unwritten cells from the visible slice. Printed spaces, concealed widths, complete wide glyphs, joins, exports and storage remain intact. Editing at the smaller width can still discard a hidden suffix. Debug and Release passed 193 package tests with 99.39% measured line coverage.

**Reproduction and cost.** Before changing the host, run `bash ~/Developer/terminal-engine-notes/research/interaction-value/run.sh "$PWD" candidate` on the parent and candidate. This optional local research checkout pins common inputs. The 384 directional cases improved from 128 to 384 coherent projections. Of 2,801 generated alternate-page cases, 180 had an out-of-range result and 187 a neighboring result before the change. All passed after it. All 2,801 primary-page cases passed in both. The recorded 100 → 80 → 100 column table went from `ID17 → ID42 → ID17` to three correct hits, with the middle offset moving from 81 to 10.

Run the resulting optimized `suite --bench` in parent, candidate, candidate, parent order. Median row projection plus search across ten measured batches, omitting each warm-up, on the same Apple silicon host with Swift 6 and whole-module optimization was 8.91 → 10.09 µs on the clipped 24-row table, 8.73 → 8.92 µs on the plain table and 29.46 → 28.67 ms for 20,000 history rows. Each batch contained 1,024 small operations or two full searches. The small clipped case paid about 1.18 µs for correctness. Treat the other differences as descriptive. These measurements exclude AppKit and concurrent intake.


## Find during output

**Decision.** In `47d85b8` the pane samples a live session value and its mutation counter together. It validates that counter before applying any outcome, including a miss or zero movement. Scroll and capture the exact display value under that same lock. Project, match, draw and deliver callbacks outside the lock. After one retry, **Output changed. Find again.** clears the actionable hit and leaves the query available. The [native cases](../Tests/TerminalPendingFindTests.swift) include pending input, both directions, the 20,000-row cap and eviction. [Admission tests](../Tests/PrismFindAdmissionTests.swift) also vary the row without changing its length, remove a match during search, change invisible state and interrupt after admission. Verify the line itself when two occurrences say `FAIL`. [The previous position](../Tests/PrismFindRetryTests.swift) requires the same query bytes, options, selection and viewport text with matching wrap and width information.

**Responsiveness.** The synchronous version still held the main actor for a median 25–26 ms on two failed large scans. `974a1ee` moves regex, queries over 512 UTF-16 units and scans over 65,536 cell positions onto a worker. Each pane has one active job, at most one replacement and room for 64 queued directions. Further presses receive visible and accessible feedback. Empty edits clear the result without projecting history. [A barrier](../Tests/Support/FindGate.swift) lets the test act after sampling and before projection. [The worker test](../Tests/PrismFindWorkerTests.swift) observed a draw and the exact `ESC [ 0 n` reply at a real child while the search was held. Next, Next, Next, Previous on `one one one` yielded offsets 0, 4, 8, 4. [Switching panes and back](../Tests/PrismFindCancellationTests.swift) initially allowed the old scroll. Retire the job on loss of focus and ignore TextKit’s restoration of selection during appearance changes. [Check target replacement, editing and cancelled regex](../Tests/PrismFindCancellationTests.swift) too.

**Optimized comparison, December 25 CST.** Same Mac, Xcode 27.3, Release without coverage. A was `7c3f216`, including the alternate-page fix, with only the two timing fixtures added. B was `974a1ee`. Run ABBA then BAAB, four fresh hosts per version. Each condition had one warmup and ten measured trials per host. [The search fixture](../Tests/PrismFindTimingTests.swift) puts `FAIL one` halfway up real Prism history immediately above `PASS two`. One append can be pending before dispatch. Periodic feeds append `tick` plus a reply request until a hit or explicit refusal. All reply bytes matched. Initial and settled outcomes agreed in all 960 measurements. This is a scheduling experiment, not a prediction for a particular machine.

| History rows and feed | A right / wrong | B right / refused | B trials with a feed | A → B median main turn, ms | A → B median decision, ms |
| --- | --- | --- | --- | --- | --- |
| 200 quiet | 40 / 0 | 40 / 0 | 0 | 1.20 → 1.15 | 0.88 → 0.87 |
| 200 pending | 0 / 40 | 40 / 0 | 40 | 1.05 → 1.01 | 0.68 → 0.68 |
| 200 every 8 or 2 ms, each | 40 / 0 | 40 / 0 | 0 | 0.84–0.85 → 0.90–0.91 | 0.61 → 0.67–0.68 |
| 2,000 quiet | 40 / 0 | 40 / 0 | 0 | 1.96 → 0.05 | 1.73 → 2.68 |
| 2,000 pending | 0 / 40 | 40 / 0 | 40 | 2.09 → 0.55 | 1.75 → 2.60 |
| 2,000 every 8 ms | 40 / 0 | 40 / 0 | 0 | 2.00 → 0.05 | 1.76 → 2.66 |
| 2,000 every 2 ms | 40 / 0 | 20 / 20 | 38 | 2.00 → 0.03 | 1.76 → 4.50 |
| 20,000 quiet | 40 / 0 | 40 / 0 | 0 | 13.33 → 0.05 | 13.10 → 20.90 |
| 20,000 pending | 0 / 40 | 40 / 0 | 40 | 13.68 → 0.64 | 13.35 → 20.67 |
| 20,000 every 8 ms | 0 / 40 | 0 / 40 | 40 | 13.46 → 0.03 | 13.21 → 38.60 |
| 20,000 every 2 ms | 0 / 40 | 0 / 40 | 40 | 13.48 → 0.03 | 13.24 → 38.58 |

A had 280 intended rows and 200 wrong rows. B had 380 intended rows, zero wrong rows and 100 refusals. Every pending append succeeded on B. Periodic output did not overlap A at 200 or 2,000. At 20,000 the median 8 and 2 ms feed counts were 1 and 4 on A, 4 and 17 on B. The earlier 240-trial pilot on the worker had 200 successes and 40 refusals. At 2,000 and 2 ms only 11 of 20 trials overlapped a feed. Expect variance around that boundary. **A busy terminal can still prevent Find from succeeding.** A surviving match alone cannot authorize a result after a mutation.

**Other work during a scan.** [The independent service fixture](../Tests/PrismFindServiceTests.swift) starts a full miss and schedules a marker, status request and one `z` at about 1 ms. Measure from the start of injection to observing that marker in the AppKit view, successful input admission and observing the resulting file on the child side. These are upper bounds, including observation time. The child must record exactly the terminal reply then `z` on every trial. Input cancels pending work.

| Rows | AppKit text, ms | Input admitted, ms | Child observed, ms |
| --- | --- | --- | --- |
| 200 | 3.73 → 3.84 | 3.69 → 3.80 | 3.80 → 3.90 |
| 2,000 | 9.63 → 3.88 | 9.59 → 3.84 | 9.70 → 4.04 |
| 20,000 | 24.49 → 1.20 | 24.48 → 1.19 | 24.83 → 2.50 |

For 20,000 rows, process physical footprint grew about 5.1–5.5 MiB on A and 5.1–5.5 MiB on B after the service trials. Process high-water RSS reached 252–258 MiB on A and 257–258 MiB on B. These figures include the host, buffers and allocator. No per-job attribution. The tests use one saved value and a pending replacement, with no persistent history index.

**Reproduce.** Run `measureFindOnAChangingTerminal()` and `measureInputAndDrawWhileFinding()` in the MoonRabbitTests Release host with `TEST_RUNNER_MOON_RABBIT_MEASURE_FIND=1`, `ENABLE_TESTABILITY=YES`, coverage disabled, isolated bundle ID and a blank update feed. Use `test-without-building` after building both hosts. For the pre-fix comparison in a disposable checkout, keep the observations and remove only assertions requiring the new behavior from the copied fixture. Discard trial index 0 in `FIND_PROBE` and `FIND_SERVICE`. The first timing field in `FIND_PROBE` is the delay to the next main queue block, followed by the decision time, both nanoseconds, then the actual feed count. Check `FIND_MEMORY` separately. Only the optional run uses all depths and feed rates. The ordinary tests use controlled inputs and assert outcomes without a timing threshold.

The combined focused run passed 40 tests in 11.55 s, including selection, input and work retirement. Lint and 178 policy tests passed. Moon Prism also built independently, with 193 passing tests in each of Debug and Release. At `47d85b8` the full host run stopped in Debug batch 16 waiting for a key window after macOS locked the screen. Keep the foreground assertion intact.

## Find the right row before another redraw

**December 26 CST.** Preserve the same [commit and retry rules](#find-during-output). Faster work is useful when the user wants to Ask about a match in moving output. In `a896795` Moon Prism builds each visible row as UTF-8, retaining the exact spelling of composed and decomposed characters, spaces for concealed cells by width, gaps, joins and clipping. `9124c80` checks for cancellation at every actual match and regex progress report and every 128th progress report on a literal miss. It retains Foundation matching and the original occurrence order.

Repeat the [Release comparison](#find-during-output) with `3b9826d` and these changes, in A/B/B/A and B/A/A/B order. One warm-up per depth and feed in each process. The remaining 40 per cell give 480 trials per version. Neither build selected the wrong line or changed its answer after pending work. All 120 pending single appends succeeded on each. Both checked every protocol reply at the controlled child.

| Rows and feed | Right before → after | Refused before → after | Median decision, ms |
| --- | --- | --- | --- |
| 200 quiet, pending, 8 or 2 ms, each | 40 → 40 | 0 → 0 | 0.67–0.87 → 0.55–0.97 |
| 2,000 quiet, pending or 8 ms, each | 40 → 40 | 0 → 0 | 2.60–2.70 → 1.34–1.41 |
| 2,000 every 2 ms | 19 → 40 | 21 → 0 | 4.56 → 1.39 |
| 20,000 quiet | 40 → 40 | 0 → 0 | 20.93 → 9.02 |
| 20,000 pending | 40 → 40 | 0 → 0 | 20.59 → 8.90 |
| 20,000 every 8 ms | 0 → 33 | 40 → 7 | 38.31 → 8.46 |
| 20,000 every 2 ms | 0 → 0 | 40 → 40 | 38.41 → 16.20 |

This moves 379 useful results to 433. Some work finishes before the first append. At 2,000 rows every 2 ms the feed actually ran in 37 trials before and none after. At 20,000 every 8 ms it ran in 40 before and 24 after. A feed may also land between application and observation. A separate 20-trial repeat in the latter case yielded 0 → 20 right. Keep the refusal when the second observation also changes. Wall-clock overlap is variable. The blocked-delivery tests remain the regression guard.

**Costs.** In the simultaneous [input and display fixture](../Tests/PrismFindServiceTests.swift), medians at 20,000 rows rose from 1.25 to 4.20 ms for the AppKit text, 1.24 to 4.16 ms for accepting the key and 2.54 to 4.31 ms for observing the child’s bytes. A second run also showed about 1.8 ms additional time to the child. The smaller cases stayed around 4 ms. Peak process RSS in the bigger case rose from 257.6–258.0 to 259.1–259.3 MiB. Physical footprint grew about 5.5 vs 6.7–7.1 MiB during those trials.

**Control.** To separate Find from ordinary output, repeat `measureService` in the same optimized candidate with and without just the `performFindPanelAction` call. Timestamp return from `dataReceived`, entry to the main actor and the send. At 20,000 rows, 40 trials per arm with 50 ms gaps gave 4.62 ms without Find vs 4.26 ms with it to observe the child. Time from feeding data to reaching the main actor accounted for most of each. The actual send took 0.03 vs 0.04 ms. Shortening only the gap to 10 ms yielded 2.39 vs 2.08 ms to the child over 20 trials per arm. Both received precisely the expected status replies and keys. Timing depends on cadence. The cross-build difference above was reproducible, but these controls do not show a corresponding penalty for initiating Find on this version. They do not measure display refresh or a person typing.

**Alternatives.** The engine change alone brought the large quiet median to 12.89 ms and still missed the 8 ms window. Suppressing literal progress callbacks brought it to 6.55 ms and 40/40 right at 8 ms. Reject that version. For repetitive unmatched input it kept working after cancellation for up to 282 ms by median case. In an isolated optimized Swift probe, fill 2,000 and 20,000 rows with 60 `x` characters each. Start a literal search for 1, 4, 8, 16, 32 or 128 `x` characters followed by `Y`. Signal start, cancel after 1 ms and measure return from the cancellation request. Five repeats per case. The largest median with the retained version was below 0.015 ms. Polling every 512 reports had little additional benefit and a slower response. The [native test](../Tests/PrismFindCancellationTests.swift) also checks a final literal hit and a cancelled scan.

**Equivalence.** The [engine regression](../Packages/MoonPrism/Tests/MoonPrismTests/LiveClippedTextTests.swift) tests every cut of a mixed-width, masked and decomposed input. Removing one concealed wide-cell space failed at every split. A separate optimized differential run with seed 528 and 2,048 steps at each initial width 2, 7, 40 and 80 produced identical 12,961,202 bytes. It exercised split reads, resize, page changes, erasures, insertions, deletions, reading, export, replies and Find. The two exploratory harnesses stayed outside production. All 194 Moon Prism tests passed in Debug and Release. The coverage run reported 2,460/2,475 lines (99.39%).

## Verify a hit in older history

**Decision, December 26 CST.** Keep `d7206b4`. A person looking for the failed run can still select it while the log advances. The first forward literal match above the live view does not depend on newly appended lines. On the one allowed retry, [verify the surviving prefix](../Packages/MoonPrism/Sources/MoonPrism/LiveSession.swift) through the **whole** destination viewport. Scroll counts only suggest where it starts. Check every row at the proposed alignment for shared cells and the same joins. Both ends must be hard boundaries inside history. [Recompute the scroll](../Sources/Prism/PrismFindSource.swift) and preserve the local offsets. Require the new mutation counter before presentation. A missing proof falls back to a fresh search. Another mutation refuses the result. The earlier sample lives at most through this retry.

**Controls.** At `126700b` the held worker failed the [one projection for two samples](../Tests/PrismFindWorkerTests.swift) check. On the candidate, the new frame, protocol reply and exact old failure all arrived. At full capacity the failure moved from 10,000 rows back to 10,001 after the oldest row fell away. Removing the eviction correction in scratch failed both [native cases](../Tests/PrismFindAdmissionTests.swift) at the movement check. Restoring it gave the right failure through accessibility, private Copy, Keep and Ask. A second conflict left no selectable hit or movement. The other PTY recorded zero writes. [850 comparisons](../Tests/PrismFindRetryTests.swift) against fresh full searches covered five widths, ten literals and seventeen stages of output. Scroll distance, selection and local occurrence offsets agreed. The [engine cases](../Packages/MoonPrism/Tests/MoonPrismTests/LiveHistoryPrefixTests.swift) cover arbitrary split points of an append, divergent histories, hard edges, page switches and resize.

**Release repeat.** A = `126700b`. B = `d7206b4`. Use the [same two optimized hosts and fixtures](#find-during-output). Run BAABABBA then ABBABAAB, one new process per letter. Drop trial zero at each depth and cadence. Each cell below contains 80 trials per build. Active means a feed was counted before the probe finished, which can include time after the selection. The pending case injects its one update before the action. The 95th percentile is the 76th ordered time.

| History and feed | Intended A → B | Active A → B | Median decision, ms | 95th percentile, ms |
| --- | --- | --- | --- | --- |
| 200 quiet or pending, each | 80 → 80 | 0 or 80 in both | 0.71–1.00 → 0.73–0.99 | 0.82–1.35 → 0.86–1.39 |
| 200 every 2 or 8 ms, each | 80 → 80 | 0 → 0 | 0.56 → 0.55–0.56 | 0.58–0.63 → 0.57–0.64 |
| 2,000 quiet or pending, each | 80 → 80 | 0 or 80 in both | 1.33–1.41 → 1.33–1.41 | 1.37–1.47 → 1.42–1.48 |
| 2,000 every 2 or 8 ms, each | 80 → 80 | 0 → 0 | 1.40 → 1.40 | 1.45–1.47 → 1.44–1.45 |
| 20,000 quiet | 80 → 80 | 0 → 0 | 8.91 → 9.12 | 9.27 → 9.48 |
| 20,000 pending | 80 → 80 | 80 → 80 | 8.74 → 8.84 | 9.10 → 9.18 |
| 20,000 every 8 ms | 76 → 80 | 43 → 80 | 8.37 → 9.41 | 16.70 → 9.68 |
| 20,000 every 2 ms | 0 → 80 | 80 → 80 | 15.91 → 8.89 | 16.45 → 9.12 |

A returned 876 intended selections and 84 refusals. B returned 960 intended selections. No wrong rows, changes after callbacks or incorrect child replies in either run. The advantage is specific to the older first match. The larger 8 ms median also deserves attention. More of B's trials saw an actual update. The deterministic two-conflict refusal remains essential.

**Other costs.** At 20,000 rows a concurrent miss took 3.52 → 3.30 ms to the AppKit marker, 3.49 → 3.26 ms to key admission and 3.64 → 3.57 ms to the child by median. Peak RSS was 259.9 → 259.7 MiB. The input medians at 200 and 2,000 rows rose from 1.64 → 3.41 and 1.90 → 3.81 ms. Process medians clustered near 1.5 and 3.8 ms. In the second series alone both builds were around 3.8 ms. Keep monitoring both cadences. This is a synthetic service test and cannot measure perceived keyboard latency. In Debug, making only the occasional earlier observation indirect reduced the preliminary request value from 760 to 104 bytes on arm64. This is the value stride, excluding referenced storage.

**Verification.** Both optimized builds were free of warnings. All 28 targeted Release tests passed. Moon Prism built and passed 201 tests in Debug and Release separately and via `make test-moon-prism`, with 2,508 / 2,523 lines (99.41%) covered. The two local filtered measurement sets are `.build/hist-verified-study.csv` and `.build/hist-confirm-study.csv`. Each row starts with the process index and build letter, then the fixture output. Regenerate them using the order and warm-up rule above.

## Ask about one kept assertion

**Question.** Can I challenge an assertion from a CLI after the live output has changed, without copying or disclosing the rest of my reading? On December 25 CST the prior command was disabled from Keep. Four cases failed before implementation. `4c7fed9` uses the same **Edit → Ask About Selection…** command and the original tab. The new draft has its own ID. The reader keeps the search, selection and surrounding text.

[Search in the private reading](images/shared-context/kept-search.png) · [Only the selected failure in a draft beside the passing rerun](images/shared-context/kept-question.png)

The [two-PTY test](../Tests/TerminalKeptReviewTests.swift) used a 720 × 482 point Debug window, a real interactive zsh and a raw child. The test injected the two later report lines at Moon Prism’s intake boundary. The 43-character assertion `R17 FAIL cache.expiry expected=60 actual=30` wrapped on screen but stayed one line when kept. Find selected it between two private markers. With a separate unsent `R18 PASS` draft and an earlier paste, ⇧⌘A opened a third draft containing just the assertion. Escape returned to the unfinished shell command. The next `z` went there alone. After a fresh review, the raw child had exactly four writes across both submissions, two matching framed pastes and two separate Returns. **Last paste** reopened each exact prompt. R18 and the private markers stayed local. The clipboard did not change.

**Ordinary quote control, December 26.** `eca79f2` repeats the same setup with plain Copy in Keep and Paste in the recipient. Check both panes use the fixture's private clipboard before writing it. The child received exactly 43 UTF-8 bytes of quoted text plus 12 bracket bytes without Return. With Ask it received 182 bytes including the question `Does this prove a bug?` and a local source address, plus 12 bracket bytes. Submission was a separate keystroke. Both preserved Find's query, the R18 question and the next shell key. Copy remains a shorter path when the person simply needs a quote. Ask adds an inspectable question, receipt and a source to revisit. The control compares transport and state, without timing a person or scoring an answer. The two cases passed in a 14-test Debug selection (10.76 s).

**Limits.** [Native selection and Copy](../Tests/TerminalKeptQuestionTests.swift) returned the same Unicode passage from both kinds of reading. Two ranges inside Keep, or a reading already flattened from two ranges, still copied together. Ask explained the gap and opened no draft. [Lifetime tests](../Tests/TerminalKeptLifetimeTests.swift) changed the selection after menu validation, closed each side independently, retired an insertion offer and left a different open tab untouched. A lost origin never substitutes the current pane. The seven Debug test methods passed in 4.749 s, with an injected key-window choice in the host. The new [foreground journey](../UITests/TerminalSharingAuditTests.swift) requires an unlocked screen.

**A partial character is a different failure.** On this Mac the native accessibility setter accepted a UTF-16 selection ending halfway through 🐇. A Swift slice could omit the character while an NSString could substitute U+FFFD. Before `e4494aa` all four [native attempts](../Tests/TerminalPassageBoundaryTests.swift) produced a reading or draft. The fix checks scalar boundaries before retaining or sharing the passage. It leaves ordinary Copy unchanged. All four now report how to reselect. The next complete selection succeeds. [Every interval in a small Unicode string](../Tests/Policy/TerminalTextRangeTests.swift) checks accepted text against its original UTF-16 units. Eleven focused native and policy methods passed in 7.727 s. Lint and all 180 independent policy tests passed.

## Compare transcript scrolling after integration

`dbef8e6` includes main through `0e884f9`. With the live selection as the source, Codex 0.173.0 and Claude Code 2.1.337 both passed the existing [delayed reply test](#hold-a-real-clients-answer-across-a-rerun). In Codex one four-unit wheel event reached the previous paragraph and the opposite event restored the end. Moon Prism stayed at the live edge. The transcript belonged to the client.

`752846f` repeats the test [from Keep](../Tests/Support/AgentSharedSelection.swift). Use [the local smoke instructions](development.md#agent-smoke-tests). The human pane retains a different marker as its live selection. The reader closes before review. The two lines in the draft, the framed paste and the separate Return still match. With B unsent, A's delayed line still resolves to `retry later`. Both clients passed three fresh runs. Codex test runs took 4.498, 4.422 and 4.380 s including its second smoke test. Claude took 2.847, 2.745 and 2.704 s. These are harness durations. Both actual CLIs used temporary profiles and scripted loopback replies. The [independent Codex observations](#live-codex-retest) are a separate sample. Independent Claude answer quality remains unverified.

**What the wheel recovered.** The [controlled comparison](../Tests/Support/PrismWheel.swift) waited for a change in the first visible numbered paragraph or its row between events. In all three Codex runs, 31 four-unit events reached `2 | retry later`. The answer had scrolled away. Reversing direction restored it. This supersedes the old wheel baseline for this fixture. The earlier five shell pages came from a different transcript and client. Event counts cannot show how long a person takes or whether a claim is supported.

**Keyboard comparison, December 26.** With the same fixture starting at 720 × 482, the pinned Codex 0.173.0 client received Control-T (byte 20) and eight Page Ups. ⇧⌘K in the app kept the visible text, then another Control-T after explicitly returning focus restored the answer. The [test](../Tests/Support/PrismWheel.swift) measured precisely 34 user input bytes at the recipient. The kept selection and its accessible text still read `2 | retry later` after the answer returned. There was no extra API request. The next shell character reached the sibling’s half-typed `echo rabbit`. The stored draft had already been closed for this transcript leg. Four fresh two-test runs passed in 4.856, 4.708, 4.776 and 4.722 s. All four took eight Page Ups or 31 wheel events. The claim was out of view at the recovered line in both cases. The wheel return now requires the actual follow-up question.

A separate scratch control needed eight Page Ups and eight Page Downs without Control-T. Another exposed a pitfall. On this client, Escape inside the transcript could show the answer while leaving `Browsing` active. The subsequent `/exit` did not appear in the composer. Use Control-T again to leave this client’s transcript. Moon Rabbit’s own Escape from Check returns to the invoking pane. Neither the CLI’s footer nor any keystroke sequence is interpreted by the app.

**Host limits.** The Mac locked during batch 16 of a full check. The UI test bundle built, but macOS refused to initialize the accessibility runner while authenticating. A separate Debug check at `752846f` omitted 16 methods requiring the foreground. Of the remaining 992, four client smokes had their standard skips. A 34-method batch consistently timed out changing a shell directory in `quitSavesEveryWindowAndTracksTheFrontWindow`. Alone it passed in 0.193 s. A one-second sample of that test host found 64 workers blocked in `NSAnimation _runBlocking`. Splitting the same input list into two fresh hosts passed 17 and 17 in 9.208 and 6.280 s. An earlier oversized 65-method reading run had also exhausted its host. The standard partitioner passed those 26 and 39 in 9.465 and 13.134 s. Merged first-party coverage across the 29 successful Debug hosts was 98.80% (11,365 of 11,503 executable lines). This partial check predates the Unicode guard. Keep the full unlocked check as the release gate.

## Check a live question in the original split

On December 26 CST, [the login-shell test](../Tests/RealCodexProjectTests.swift) separated two variables. Run `make test-codex` with the [pinned executable](development.md#codex) and set either, both or neither of these test-runner variables.

- `TEST_RUNNER_MOON_RABBIT_LIVE_RERUN=1` leaves the original zsh on the left with `echo still-` unfinished and run B's success on screen. Without it, the source closes during the held reply. A new shell on the right records `echo rabbit` and eventually `z`.
- `TEST_RUNNER_MOON_RABBIT_KEEP_EVIDENCE=1` takes A’s passage from Keep with a different live selection. On Codex, it also exercises Control-T and client scrolling after Check. Otherwise start from the original terminal selection.

The old fixture **started** at 720 × 482. Closing the source disconnected its pairing, so Check actually opened at 1108 × 482 with 26 full rows. That case verifies recovery after the original shell is gone. The two original live jobs are the compact comparison.

| Client and source | Selection | Check frame, pt | Full recipient rows | Result |
| --- | --- | --- | --- | --- |
| Codex 0.173.0 with replacement sibling | Live and Keep, once each | 1108 × 482 | 26 | Both passed |
| Codex 0.173.0 with original shell | Live twice, Keep twice | 720 × 482 | 20 | All four passed |
| Claude Code 2.1.337 with original shell and a second tab | Live three times, Keep twice | 720 × 482 | 18 | All five passed |

Each scripted client rendered 40 columns. In the first compact Codex attempt the test expected both options beside the draft. `Needs Input · Right pane` was correct. Only the question and first option fit in six rows. Wait for that state in the test. Activate the accessible **Show Terminal** button, verify 24 rows, both choices and `Draft · Did it recover?`, then explicitly choose the second option. The original shell kept focus until that press. It finished `echo still-xx` after Codex returned to its login shell. The closed-source control uses ⇧⌘U.

[Each successful Check](../Tests/Support/AgentSharedSelection.swift) kept the scripted claim and address, the uncertainty sentence, the question asking for the timeout line, and the selected `retry later` together. [Check the first and last glyphs](../Tests/Support/VisibleGlyphs.swift), including TextKit 2 segments for the kept selection. The input recorder found no additional user bytes during review of the answer, inspection of **Last paste**, Escape or pending callbacks. It counts complete cursor reports separately. In the live Codex case it also checks **Show Terminal** before and after the two choices appear. B stayed unsubmitted. The OpenCode status smoke passed separately. These are native AppKit and PTY tests against scripted loopback replies. They measure compatibility and visibility. Only the earlier [independent Codex trials](#live-codex-retest) test actual answers. Independent Claude answer quality remains unverified.

## Separate host exhaustion from a lost key

On December 26 CST at `62a4a05`, the locked Mac ran the 997 Debug identifiers independent of a foreground key window. `keyboardCanLeaveFindAndPickerWhenTheChildTracksThePointer` failed twice with the same 40-method list. The two child jobs reported all seven writes cancelled at teardown. The same test passed alone in 0.337 s. `quitSavesEveryWindowAndTracksTheFrontWindow` again timed out in a 34-method host. Both failures were in legacy SwiftTerm test fixtures. A one-second sample of each stuck process showed 64 concurrent workers in `-[NSAnimation _runBlocking]`. This does not establish the cause of the [earlier byte discrepancy](#stop-at-the-first-unexpected-byte).

The identical two lists divided in half passed in four fresh hosts (20, 20, 17 and 17 methods). Concatenating each pair reproduced its input list byte-for-byte. The 30 successful result bundles covered each selected identifier once, with the four normal client skips and an ANSI contrast report. Merged first-party line coverage passed at 98.81% (11,398/11,535). Sixteen foreground methods were still outside this supplemental run.

**Decision.** `66483e0` reserves at least two slots per `TerminalWindowTests` method in the [shared partitioner](../scripts/partition_tests.py). The 48-slot budget, ten-slot matrices, selection, timeouts, checks on results, lint and coverage criteria remain intact. Rebuild the batches with each failing case using both the complete enumeration and the supplemental selection. All four 24-method batches passed in 5.64–11.49 s. A cost of two slots per *parameter case* also passed all four groups, but would raise the full Debug host count from 28 to 52. The chosen allocation uses 40. The [regression](../scripts/test_partition_tests.py) starts with the observed counts of 8 and 14 parameterized methods in the two failing groups and checks membership, order and isolation for both Debug discovery and optimized selections.

## Exercise drag cancellation in both runners

On December 26 CST `make test-policy` ran the top-level drag test, but Swift Mutation Testing 1.7.1 reported no activation for either change to [selection drag invalidation](../Sources/Policy/TerminalSelectionDrag.swift). Swapping the ternary and changing `&&` to `||` were the only two undetected mutations out of 241. Putting the same assertions in a [named suite](../Tests/Policy/TerminalSelectionDragTests.swift) made both changes fail their intended test. `make test-policy` passed 180 tests in 43 suites. `make test-policy-mutations` detected 241/241 with zero survivors, timeouts, uncovered changes or integrity warnings. The baseline is unchanged. This is the local Xcode 27.3 result. Repeat with the CI toolchain.

## Separate a valid reference from a supported claim

The [facilitator instructions](shared-context-handoff.md#can-a-person-catch-a-false-claim) compare ordinary paste, a reference to the entire selection, and a citation of one line. The [zsh fixture](../scripts/fixtures/check-upload.zsh) accepts only the corresponding synthetic paste. It makes three false claims across the six logs. It cannot measure whether a person notices one or whether a model would produce it.

**PTY preflight, December 26 CST.** Use a fresh temporary home and a 40-column, 24-row PTY. Send all 30 rows in one bracketed paste, with no question. Plain output took 458 or 459 bytes. Numbered Ask took 719 or 720, before 12 framing bytes. Across six samples, three routes and two transcript lengths, all 36 waited for Return, printed exactly the assigned statements once and accepted `agent-` followed by `end` and Return. The temporary home stayed empty. Each of six mismatches stopped without a reply. They included both markers, a missing line, an altered citation example, a later run, a question and an invalid ID. This was a local scripted check without an agent.

**Native comparison.** A temporary Debug test at `4a8991a` used AppKit controls in a test-selected window, a private pasteboard and the script on two real PTYs. Use sample A with a one-second delay, then run the other 120 rows and shrink from 1220 × 760 to 1220 × 448. Before Return, each route delivered one paste, no reply. Ask’s receipt matched the visible preview with the question empty. All six route and transcript combinations kept `agent-` for completion and placed the next `z` on the left. No route changed the clipboard after the initial Copy or Ask.

| Original wait of 7 s, reported as 25 s | Ordinary paste | Whole excerpt | Line 24 |
| --- | --- | --- | --- |
| Quiet, before checking | Visible, 24 rows | Visible, 22 rows | Visible, 22 rows |
| After 30 progress lines | Five four-line wheel events recovered it at an offset of 20. The claim scrolled away. | Selected all 30 frozen lines. The wait was outside the initial 108 pt clip. | Selected `retry after 7 seconds`. The first and last glyphs and the contradictory claim were visible together. |

The shell's latest request was 5 seconds with 2 elapsed. Neither original fact remained in that pane. The quiet condition shows why the rerun alone cannot establish a benefit. Compare methods on correct human decisions before drawing conclusions about time or ease. The wheel count is a number of injected AppKit events, independent of touchpad gestures. This preflight does not establish foreground activation or speech.

## Keep a menu bound to one continuous selection

At `dc1e0db` two native [context-menu tests](../Tests/TerminalCitationMenuTests.swift) exposed opposite failures. An unrelated update from `Working 1` to `Working 2` disabled **Reveal Evidence** for the unchanged address. Clearing and reselecting the same coordinates enabled a held item and let it reopen the reader. After fixing the selection path alone, moving focus away and back still revived the item.

Retire the old watch on an independent change of selection, loss of first responder or window change. TextKit's internal restoration during a verified draw preserves it. Validate **Reveal Evidence** against the same watched token as the title bar. Ask and Share still require the original presentation. A passive menu update never draws. If input arrives between validation and dispatch, an actual action checks the pending frame once and refuses a changed number.

On December 26 CST, 17 focused Debug methods passed in 3.364 s in a test-selected AppKit window. They include both pending updates, both interrupted selections, delivering a held action directly to its native target and pressing a fresh title-bar button. The new tests check the first responder, exact text, open drafts, private clipboard and zero PTY writes through pending callbacks. Keep the three menu methods in the optimized Release selection in `scripts/check`.

## Try literal and question-free pastes

**December 26 CST, `5a00c29`, isolated Debug test hosts.** Reuse the [client checks](development.md#agent-smoke-tests) with both original panes at 720 × 482. In a scratch copy change only the synthetic sources, expected selection, Claude paste count and the two fixture matchers together. Preserve private markers immediately outside the selection. Compare the selection, **Exact prompt**, **Last paste** and one bracketed write byte-for-byte before Return. Require the literal body in the subsequent loopback request. Keep the original `/` or `!` question prefix in the question variants.

| Selected text, in order | Prompt bytes | Codex 0.173.0 | Claude Code 2.1.337 |
| --- | --- | --- | --- |
| `cache miss` and `retry later`, no question | 150 | Live passed | Live passed, collapsed +4 lines |
| Same two lines, then an empty line, an indented code fence, decomposed text and the closing fence | 237 | Live and Keep passed | Live and Keep passed, collapsed +11 lines |
| Same six, with two leading spaces on the first and an empty seventh line | 244 | Live and Keep passed | Live and Keep passed, collapsed +12 lines |

To reproduce rows 3–6, append the following four strings with LF separators. Use two spaces wherever indicated. Keep the last two spaces on the closing fence. The seventh line in the last variant comes from one additional LF.

```json
["", "  ```text", "  cafe\u0301 🐇  ", "  ```  "]
```

The larger samples left 17 complete Codex rows and 15 Claude rows in Check. The small one left 20 and 18. All ten client journeys reached the saved second line, including a different active live selection for the four Keep journeys. These byte counts exclude the 12 framing bytes, Codex’s separate test paste and final typed period, and Claude’s own wrapper. This verifies client compatibility with specific literals. It does not establish model interpretation.

## Answer the request for one fact

Both [pinned CLI tests](development.md#agent-smoke-tests) now [continue after Escape](../Tests/Support/AgentClarification.swift) while both drafts are open. Before typing, require a quiet user-input trace and the CLI as first responder. Type `timeout 12s` as native key events. Require exactly those 11 bytes and the visible composer before Return. After the deliberate Return require 12 bytes total. The scripted answer attributes the timeout to the person and cites A for the retry. Follow the second answer’s own reference. Verify both displayed statements, the accessible selection of `retry later`, Escape, the prior receipt and B's unsent question. Keep the independent input checks for the other job.

The [Codex fixture](../scripts/mock-codex-responses.py) initially rejected the legitimate third user block. Codex replays its environment, the original message and the new text. [Claude](../scripts/mock-claude-responses.py) combined one new text block with the earlier tool result. Both fixtures require the same reader's earlier request. Run [the negative cases](../scripts/test_codex_project.py) and [Claude replay checks](../scripts/test_agent_smoke_build.py) for extra text, a changed ID and wrong tool answer. The Codex event sequence also rejects early or repeated submissions.

A scratch trial showed why order matters. Issuing the follow-up first moved the older URL outside Codex’s viewport, failing the link check. Compare the transcript, link and wheel on the first answer before entering the next turn. Preserve the separate new answer and keep its citation available. These trials use real clients and scripted replies. They cannot score model accuracy.

**Repeat, December 26 CST.** Seven paired journeys passed the final assertions. Codex ran each combination of live or kept selection with the original or a replacement sibling. Claude Code ran twice from the live selection and once from Keep. The same invocations included four independent Codex status checks, bringing the total to eleven passing methods. For the two Keep comparisons, reaching the original line in Codex took nine Page Ups with the original split or eight with the new sibling. A separate wheel pass took 31 injected events in each. The answer was outside the viewport at that point. These are observations of one fixture, not a measure of time saved. `make lint` and all 224 Python tests under `scripts` passed with local build services available.

## Keep the character behind the painted cell

**Question.** Does finding a literal character produce the same selection everywhere? In `c47872f` a controlled child printed three rows. The middle one held `A`, one of U+2028 or U+2029, and `B`. Keep Visible Text and Find used the original scalar. Find for the visible replacement failed. Finding the original highlighted `A�B`, and accessibility, Copy and Ask returned the replacement. A genuine U+FFFD, decomposed acute accent and emoji survived as written.

**Decision at `28ab876`.** Tag just the two substituted cells in AppKit. Read from the displayed frame with the tagged spelling restored. Compare the source characters when a redraw would otherwise retain an identical-looking selection. The one-cell layout, UTF-16 positions and masking stay intact. Soft wraps still contribute no text.

- Both regressions failed before the change. [The controlled child](../Tests/TerminalSharedFindTests.swift) includes a supplementary character, two consecutive line separators, a real U+FFFD, a paragraph separator, and one SGR-concealed separator. Find, plain and attributed accessibility, the private clipboard, both Keep paths and Ask agreed before and after pending callbacks. The hidden separator contributed one space. The recipient received zero bytes.
- [The native view](../Tests/PrismViewPaintTests.swift) distinguishes a soft wrap between separators and preserves underline styling. Replacing either separator with its lookalike cleared a held selection. Fourteen focused Debug methods passed.
- A separate scratch check with the initial implementation inserted that synthetic line with an explicit question through both raw reader controls above, with and without resizing. All four recorded the same bytes as their own preview with framing (267 bytes), then a separate CR. This checks the app and PTY. A client may apply its own text conversions.

## Check what the client submitted

**December 26 CST, `28ab876`.** Keep the [two-run scenario](development.md#agent-smoke-tests), including the private markers, recipient check and pending B. In an isolated checkout append `" A\u2028B\u2029C\ufffd"` to `cache miss` in the synthetic project shell and Claude shell. Leave `retry later` on line 2. Use `sourceText` for the original selection’s offsets and the same suffix in the two strict prompt matchers. Run the direct and Keep variants against local scripted replies. Each sharing preview was 199 UTF-8 bytes. The clients use different initial question characters in these fixtures.

| Boundary | Codex 0.173.0 | Claude Code 2.1.337 |
| --- | --- | --- |
| Exact prompt → one framed app write, before Return | Matched on both paths | Matched on both paths |
| User text in the loopback request, accounting for each client’s wrapper and fixture input | Both full matches preserved U+2028, U+2029 and U+FFFD | Both strict matchers rejected the request. The appended string was `" A\nB\nC\ufffd"` |
| Check the saved line and type one more fact | Both passed, 20 CLI rows visible at Check | Both passed after changing just those two expected separators in the scratch server, 18 rows visible |

The adjusted Claude comparison required the exact 195-byte body inside its paste wrapper. Unnumbered line feeds in a request can therefore come from the client. A printed `2 |` still refers to the second line of the saved excerpt. Leave the checked-in ordinary matchers strict. Preserve literal text and keep **Last paste** tied to writer admission. Moon Rabbit cannot attest to a later client request. No independent model was asked to interpret this case.

## Read just the selected cells

**A native mismatch.** The application already restored literal separators in Copy and Ask. A Services request using the same native selection still received a painted newline at a soft wrap and replacement characters for real U+2028 and U+2029. On `d7206b4` three of four cases in the [pasteboard experiment](../Tests/PrismSelectionExportTests.swift) disagreed with Copy. With a two-line selection, the capture path also restored the entire attributed viewport twice when any row had a separator.

**Decision at `b472b4f`.** Save the UTF-16 offsets of painted row breaks, with no additional text. Slice the selected attributed text, remove only the soft wraps inside it and restore only tagged placeholders. Use those characters for Copy, selected accessibility text, Services, Keep, Ask and the citation watch. Full accessibility queries can still project the whole viewport. The [two-pane test](../Tests/TerminalSharedFindTests.swift) now compares Services too. The masked character, neighboring runs and the unselected history stay out of the exported passage. Ordinary multi-range Copy still joins ranges with LF. Numbered drafts require one passage.

**Rich text is optional.** In this AppKit build one RTF round trip composed a decomposed é. Another dropped an actual replacement character and changed a paragraph separator into LF. Offering rich text but returning no data let a receiver choose an empty format. Prepare only the requested types that reproduce the literal UTF-8. Verify styled output with the native decoder. Preserve the underline on the second character of a wrapped `ab`. Fall back to plain text when requested. An unsupported request, a layout separator alone or a lossy RTF-only request leaves the private pasteboard alone. This exercises AppKit's Services writer directly, without launching a third-party service.

**One more stale case.** A trailing Unicode line separator can be part of the explicit selection around a valid reference. Changing it to a paragraph separator displays the same glyph. In the first attempt the selected address survived and the old offer reopened after the characters changed back. Compare the original bytes inside that exact span. The old offer now stays retired, with the CLI focused and no input.

**Release comparison.** See [the timed fixture](../Tests/PrismPassageCostTests.swift). In a disposable checkout at `d7206b4` add just that fixture, then compare it with `b472b4f`. Use the Release host configuration [above](#find-during-output) with `TEST_RUNNER_MOON_RABBIT_MEASURE_PASSAGE=1` and `measureOnePassageWithoutCopyingTheViewport()`. Run BAABABBA, with B as the implementation. Keep a real synthetic child open. Present rows of colored output and select exactly `Café 🐇` and `retry later`. Vary only a separator in the first, unselected row. Then select all. Verify each result and zero child writes. The control changes one cell through the ordinary view's presentation method on a grid of the same size. In each fresh process discard three samples and take the median of 25. These are medians across four processes per build, in milliseconds.

| Grid | Two lines | Two lines, separator elsewhere | Select all, with separator | Ordinary presentation |
| --- | --- | --- | --- | --- |
| 86 × 26 | 0.282 → 0.0055 | 0.714 → 0.0056 | 0.711 → 0.260 | 1.934 → 1.944 |
| 175 × 54 | 1.149 → 0.0052 | 3.193 → 0.0052 | 3.171 → 1.026 | 7.319 → 7.331 |
| 307 × 63 | 2.417 → 0.0055 | 6.309 → 0.0054 | 6.310 → 2.163 | 14.922 → 15.173 |

The earlier ABBABAAB trial measured 6.687 → 0.0053 ms for the large two-line case and 15.243 → 15.170 ms for the large presentation. Keep the offsets. The trials measure selection capture and view text preparation only. They exclude service conversion, prompt layout, input processing and display refresh. The development copy of the earlier fixture used the restored view text for the full-selection expectation, outside the timed operation. The committed fixture checks against Prism's rows. Local filtered observations are `.build/span-compare-observed.csv` and `.build/span-integrated-observed.csv`. Twenty targeted Debug tests and 30 optimized checks including pending citations passed.
