# Start here for shared context

**Experimental Moon Rabbit · Implementation branch `codex/shared-context-implementation` · Started at `e97befe`**

Read [AGENTS.md](../AGENTS.md) and the [design decisions and native screenshots](shared-context.md). This handoff is self-contained. The private chat, local build products and the original mock are unnecessary.

## Current evidence

Use the implementation branch for continuation. The prototype and design refs below are historical comparisons. All new measurements use synthetic data on Apple silicon, macOS 27.3.1 (26C91), Xcode 27.3 (27C47), unless noted. CI pins 26.6 (17F113). The desktop was locked during the initial runs. A test-supplied key window exercises AppKit dispatch without proving foreground activation.

| Revision and configuration | Question and observation | Limit and resulting decision |
| --- | --- | --- |
| `e97befe` → `f7d36eb`, Debug | Does the original menu preserve both running jobs? Three baseline tests passed. The new interactive zsh and raw reader test passed in both split directions. The shell recorded `echo private-xx` plus Return across Ask. The second child recorded exactly the preview in one bracketed paste, with no Return. Six independent stale menu cases rejected replacement by exec, changed focus, draft close, history, unbracketed mode and a busy writer. The two tests took 4.295 s together. | The first busy test counted the earlier input byte after a decoder event drained it. Verifying that byte before recovery and checking the final sentinel independently ruled out a retry. Keep the original menu as the comparison. Next exercise simultaneous real clients. |
| `29347ad`, Debug, original menu | Do the real clients behave the same way? Claude Code 2.1.337 passed in 2.626 s, including a second native tab. Codex 0.173.0 passed both smokes in 4.766 s, including the login project in 1.469 s. Both launched in the right split before capture. Both accepted only the requested lines, required a separate Return and revealed “retry later” after the left pane redrew. The Codex source closed while the response was paused. | Fixture durations include setup. They say nothing about human task time. Claude collapsed the entire seven-line paste to one label. Codex displayed both numbered lines. Neither sent a delivery acknowledgment to Moon Rabbit. Keep review available after paste and distinguish writer admission from client receipt. |
| `d74d05c`, optimized Experimental | Does prefix editing help in the actual sidebar? Median full rebuild vs prefix update in ms was 0.332 vs 0.254 at 3 lines, 1.062 vs 0.432 at 1,000 and 3.992 vs 0.490 at 10,000. All preview bytes matched. Both live split cases and all six menu races passed in the same optimized build. | Run `sharingExpandedPreviewTracksEditsInADockedDraft()` with `TEST_RUNNER_MOON_RABBIT_MEASURE_PREVIEW=1` in xcodebuild’s environment. Alternate order, discard three warmups and take the median of 15 pairs. This measures updating the text and laying out the host, excluding typing and display latency. Keep prefix editing. |

## Current implementation notes

- `c44d204` distinguishes **Paste queued** from submission and uses a bounded question or excerpt hint alongside the ID. Ask starts in the question and Share Selection starts in the excerpt. Both return to the live terminal on Escape. All 48 focused tests passed in Debug.
- The reader refactor keeps one main-actor `TerminalReading` with the original controls and an optional draft in `TerminalReadingWindows.drafts`. Only standalone or detached readings require a window. Closing a reading invalidates lookup and stale copy actions before editor teardown. Native tests cover repeated detach and close, dismissal while editing, and releasing the source session.
- The combined Debug selection of 78 tests consistently lost PTY writes late in one host. In a temporary isolation test, 98 consecutive Prism launches without windows wrote and read successfully. Opening one native window per launch stalled on write 64 with only 14 descriptors open. A stack sample of that synthetic host found 64 concurrent workers in AppKit’s blocking animation loop. This observation is specific to the locked desktop. Using the project’s 48-slot Debug batches for the same 78 identifiers passed 45 tests in 9.192 s and 33 in 11.135 s. The optimized selection now uses the same partitioner and checks every result. No timeout or coverage threshold changed.

## Original starting points

Two local Git branches contain the same design record. Neither changes `main`.

| Branch | Contents | When to use |
| --- | --- | --- |
| `codex/shared-context-design` | This handoff, the decision record and two native captures over the original base | Start a fresh implementation from the design. |
| `codex/shared-context-prototype` | Everything above plus the macOS implementation, tests, fixtures and walkthrough | Recommended when continuing the existing work. Inspect the prototype before replacing it. |

From a clone that has these refs, create an independent working branch without disturbing other checkouts. Choose just one starting point.

```sh
git worktree add -b shared-context-next ../moon-rabbit-next codex/shared-context-prototype
cd ../moon-rabbit-next
git diff --stat codex/shared-context-design..HEAD
```

For a fresh implementation, substitute `codex/shared-context-design` in the first command. Inspect the reference code with `git diff codex/shared-context-design..codex/shared-context-prototype`. These names are local starting points, with no dependency on a hosted repository. The file map and measurements below refer to the prototype.

## Opening instruction for the next agent

> Own implementation of shared context in Experimental Moon Rabbit. Read AGENTS.md, docs/shared-context.md and this handoff. First reproduce the two-pane workflow below. Keep the user's original shell live and private, require an explicit selection and a separate delivery action, and make every citation verifiable against the saved excerpt. Prioritize a visible, user-chosen recipient over automatic routing. Proceed in small tested changes. Record evidence, uncertainties and the next step in this file. Save foreground-only checks until the Mac is unlocked. Keep all tests on synthetic data and local model fixtures by default.

## First acceptance test

The prototype exercises a real interactive shell and real agent CLIs. The most valuable missing demonstration combines **two simultaneous jobs** in one native split. Begin there.

1. Launch a controlled interactive zsh on the left. Print `private-before`, `cache miss`, `retry later` and `private-after` on separate lines. Leave part of a command unsubmitted. Start a controlled bracketed-paste reader on the right. Capture each PTY's input and the test pasteboard change count.
2. Select just the middle two lines and click **Ask**. Enter a question. Verify both PTYs and the pasteboard are unchanged. Expand the exact prompt. Return to the shell and complete the private command. Have both children emit new output. Assert byte-for-byte prompt equality before any further action.
3. Focus the right pane and insert through the native menu. Exactly one paste with the reviewed text should reach the right child, bounded by bracketed paste markers. No Return, surrounding marker, private command, path, later output or clipboard change is permissible. Repeat identical keystrokes in the left pane to catch accidental input coalescing.
4. Change the recipient, switch focus, close the draft, scroll back, disable bracketed paste or block the writer between menu preparation and action. Test each race independently. Assert zero unintended writes immediately and after pending work drains. Never deliver a rejected request later.
5. Repeat with Claude Code and Codex against local model fixtures. Submit in the client separately. Return a citation to line 2 after the human pane has redrawn. Following it must select `retry later` in the saved reading. Closing the draft retires the reference. Closing the source first must preserve the draft.

## Implementation order

| Order | Decision and owner | Exit evidence |
| --- | --- | --- |
| 1 | Reproduce the split scenario with the existing menu before changing UI. Verify keyboard and mouse focus, narrow windows, native tabs, both split directions and full screen. | One complete run per client with the private markers absent. Record the first failing step and fix it at its owner. |
| 2 | Clarify the boundary in the UI. Replace the broad **Private shell** label with precise sharing language. Show a short human-readable draft label alongside its ID when choosing between several. Distinguish a queued paste from confirmation by a client. | A first-time user can tell what will be included, who could receive it and whether it has been submitted. No additional settings. |
| 3 | Separate the draft's lifetime from its presentation before introducing a second presentation. The prototype moves content between an offscreen reader window and the sidebar. Preserve the tested reader behavior while moving ownership to one main-actor draft object with a reusable AppKit view. Keep the app's existing reader collection as the lookup owner. | Switching, detaching and closing are idempotent. No lost field edits, duplicate observers, orphan windows or retained terminal sessions. |
| 4 | Implement explicit pairing to a visible split as described in the decision record. Store the weak recipient and job generation at the window controller. Derive pure readiness from immutable snapshots in `Sources/Policy/`. Revalidate at the PTY boundary. | Changing the foreground job invalidates the binding. No auto-launch, inference, auto-submit, silent redirection or permanent third column. |
| 5 | Evaluate the typed adapter only after measuring a limitation of the plain-text path. Start with a fake recipient. Keep it separate from terminal parsing. | Demonstrate a concrete benefit and negative tests for a wrong recipient, stale acknowledgment, duplicate event, oversize request, revoked delivery and a request for more text. |

### Code map in the prototype

- **Selection and routing** live in `Sources/TerminalAskButton.swift`, `TerminalSelectionMenu.swift`, `TerminalSharingCommands.swift` and `TerminalReadingCommands.swift`. Check the focused session again before capture. Ordinary Copy and retained readings remain independent.
- **Policy** lives in `Sources/Policy/SharedExcerpt.swift` and `SharingWindowGeometry.swift`. Match UTF-16 ranges to AppKit and use UTF-8 for byte limits. Keep policy free of AppKit, clocks and I/O.
- **Presentation** lives in `Sources/TerminalSharingSidebar.swift`, `TerminalSelectionSharing.swift`, `SharedSelectionLayout.swift`, `SharedPromptPreview.swift`, `TerminalReadingWindow.swift` and `TerminalWindow.swift`. Route keyboard actions through the actual host window. Respect composition, focus and workspace restoration.
- **Delivery** runs from `Sources/TerminalInsertionMenu.swift` through `Sources/SwiftTerm/PrismSharedInsertion.swift` and `PrismWriter.swift`. Source validity is checked in `TerminalSelectionCopy.swift`. The two operations use different identities. Never conflate the pane that produced text with the intended recipient.
- **Fixtures** include `Tests/Support/SelectionFixture.swift`, `AgentSharedSelection.swift`, `Tests/TerminalSharing*Tests.swift`, `Tests/PrismSharedInsertionTests.swift`, `Tests/Policy/SharedExcerptTests.swift` and `UITests/TerminalSharingAuditTests.swift`. Keep selector lists in `scripts/check` current.

## Evidence from the prototype

Local Apple silicon runs used macOS 27.3.1 and Xcode 27.3. CI pins Xcode 26.6. These figures describe one checkpoint.

| Check | Observed result | Limit |
| --- | --- | --- |
| Focused native and policy tests | 95 passed in Debug and 95 in optimized Experimental. The focused coverage report showed 1,131 of 1,136 executable lines in the 15 newly added production files. | Existing modified files and whole-repo thresholds need the aggregate run. |
| Interactive zsh | A command begun before Ask finished afterward in the original shell. The copied prompt matched only the chosen excerpt, instructions and question. | Single shell, with test-controlled input. |
| Claude Code 2.1.337 and Codex | Two final rounds, each passing the Claude test and both Codex tests. The shared flows checked paste, explicit submission and a line citation. | Real CLI binaries with isolated profiles and loopback responses. No evaluation of a live model or of simultaneous human and agent PTYs. |
| Build and quality | Lint and source checks, 153 policy tests, 220 tooling tests, four host type-check configurations, regular Release and Experimental builds and Experimental signature verification passed. | Local build. Accessibility test bundle compiled. Foreground UI remains pending. |
| Native layout | In an offscreen render the window grew from 720 × 482 to 1108 × 522 points. The terminal stayed 692 × 428 and its revision stayed at 8. The selected text passed the rendered contrast test in Aqua and Dark Aqua. | One available screen size for the geometry measurement. The screenshots contain synthetic output. |

**Prompt editing experiment.** In an optimized earlier standalone view, alternate rebuilding the expanded prompt with replacing only the question prefix. Use 3, 1,000 and 10,000 copies of the same line. Time update and layout, discard the first three iterations and take the median of 15 per method. Check the entire prompt after each edit. Paired medians in milliseconds were 0.374 vs 0.242, 1.387 vs 0.454 and 5.164 vs 0.543 respectively. Keep prefix-only editing. Remeasure in the docked view before drawing end-to-end performance conclusions.

## Verification still due

- With a locked desktop, work through `make tools`, `make lint`, `make test-policy`, `make test-moon-prism`, `make test-hosted-accessibility`, `make test-claude`, `make test-codex` and `make experimental` as available. The CLI tests require the project binaries. Use `MOON_RABBIT_CLAUDE_BIN` for the pinned executable. See [development](development.md#agent-smoke-tests). Avoid concurrent Xcode actions using the same derived data.
- With an unlocked desktop, run `make check`. An earlier run passed 170 Moon Prism tests, then `approvedQuitReopensTwoTabGroupsAndOneStandaloneWindow` timed out waiting for a key window. macOS authentication also prevented UI runner discovery. Reproduce both before attributing any failure solely to the lock. Verify `testSharedSelectionQuestionCopyAndReveal`, accessibility audit, real focus and the [VoiceOver exercise](voiceover-evaluation.md). Recheck on the CI toolchain. Coverage requirements are 95% overall and 90% per file in each project, with 100% for app policy.
- Before changing the default, compare the current menu and explicit pairing with first-time users. Counterbalance order. Ask them to share two lines, continue working, identify the recipient and reopen a citation after a redraw. Record task success, time, focus switches, wrong-recipient attempts and which text they believe was sent. Any accidental disclosure, submission or lost input blocks adoption. Prefer the simpler flow if pairing does not reduce confusion or task time. Record counts and timings only, without user terminal contents.

## How to update this handoff

After each experiment add the commit, configuration, question, observed result, limitation and next decision. Keep accepted design changes in [shared-context.md](shared-context.md). Preserve negative findings and label unverified proposals so the next session can continue without reconstructing the chat.
