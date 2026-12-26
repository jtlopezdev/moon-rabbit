# Start here for shared context

**Experimental Moon Rabbit · 25 December 2026** · [Decision record](shared-context.md) · [Competitor findings and reproducible checks](shared-context-research.md)

> Continue in `codex/shared-context-implementation`. Read [AGENTS.md](../AGENTS.md), inspect the latest commits and worktree, then complete the first missing check below. Keep Moon Rabbit a fast terminal with one contextual Ask action. Preserve the user's working shell. Give the agent only the approved evidence, an exact way to cite it and a way to ask for one missing fact. Use controlled children and loopback clients. Record the result here. Leave foreground checks for an unlocked Mac.

**First priority · Ask → Check.** Give the person an obvious way to verify the agent's claim and give the agent enough context to make a bounded claim. Use the [same contextual button](shared-context.md#make-checking-as-easy-as-asking) for Ask and Show Line. Preserve the menu and modifier-click paths. Compare the proposed cue with the existing shortcut before adding any other surface.

**Test with a second run.** The original two-pane menu already worked with Claude Code and Codex. The next question is whether the pair can still agree on which run the answer concerns. Verify the paired path before adding any other feature.

### Equal success criteria

- **Human.** Without knowing a shortcut, identify exactly what will leave, inspect the cited line after a rerun, then return to the half-typed command. One contextual control, no extra window or automatic focus change. Verify keyboard activation, VoiceOver name, focus return, ordinary Copy and the case where a reference closes between selection and click.
- **Agent.** Given only A's two lines, identify the cache miss, cite the first line with A's actual ID (for example, `MR7A31BFC0:1`), avoid inventing the reason for the retry and ask for one relevant missing fact. On receiving a fresh excerpt, distinguish it from A. When reporting computer work, identify the check actually performed and its outcome. A model that abstains correctly should beat a confident unsupported answer.
- **Cost.** Compare the [proposed wording](shared-context.md#what-an-agent-needs) with the current prompt. In the two-line example it adds two UTF-8 bytes and a neutral first line. Keep single-line citation examples in range and omit an empty question section. Update both CLI fixtures and exact-preview tests together if adopted. Byte size alone does not predict model quality or token count.

## What to borrow and what to test next

| Priority | Borrow | Moon Rabbit's acceptance test |
| --- | --- | --- |
| 1. Know the receiver | Daintree checks the destination and kind of action again. Next Term tests actual client formatting. | Review moves zero bytes. Confirm once. A stale button, job change, recipient input or edit followed by undo cannot reuse approval. A new deliberate review can repeat identical text. |
| 2. Reopen what was offered | Warp distinguishes pending and attached context. HerdDog makes quoting a small part easy. | Use the existing compact status to inspect the last queued version after a collapsed paste or draft edit. Resolve citations against the saved lines, including an empty line. |
| 3. Explain limits only when needed | korTTY checks the outgoing selection before preview. | Precompute the fixed cost of numbered lines. Count the question and 12 framing bytes before offering insertion. A rejected draft remains available. Offer a smaller selection through the existing Ask interaction. Never truncate, mask silently or attach a file. |
| 4. Remove friction | cmux lets people return to work that needs them. | Reuse the existing Needs Input action. Test removing duplicate headings, persistent hints and visible IDs. Add no new badge, preference or shortcut. Keep keyboard and VoiceOver access to secondary actions. |

### Two-run acceptance test

Use `Tests/Support/SharingSplit.swift` and `Tests/Support/AgentSharedSelection.swift` in the implementation branch. Exercise a real zsh beside a controlled reader, then beside each real CLI with local model responses. Preserve the original menu as the comparison.

1. **Run A.** Print private markers around `cache miss` and `retry later`. Start a private shell command. Select only the middle lines, click Ask and add a question. Check both PTYs and the pasteboard before any later action can hide a write.
2. **Review.** The actual destination is visible. Insert once, then try the stale action. Expect exactly one bracketed paste matching the preview and no Return, extra input or clipboard change. Submit separately in the CLI. Hold the response.
3. **Run B.** Finish the private command, including two identical keys. Run again with `retry succeeded` on line 2. Edit the question, then create a second excerpt. A's last queued text must remain inspectable. B must stay local.
4. **Return.** Release A's reply citing line 2. Arrival leaves focus and B alone. Following that citation selects `retry later` in A. Repeat after closing the source. Closing A retires its local reference.
5. **Failure order.** Repeat independently with a changed tab, sheet, busy writer, scrollback, disabled bracketed paste, replacement job with the same title, marked IME text, an occupied composer and a late completion. Verify immediately and after pending work. Known failures decline without a write or retry. When the CLI's state is unknowable, require human review and never clear its input.

### Findings worth a regression test

- A [Swift probe](shared-context-research.md#what-the-local-policy-actually-did) found that a 220,000-byte sample became 1,099,049 bytes after formatting. Test one byte either side of the final limit and a question edit that crosses it. Preserve the optimized prefix-only update.
- An empty final line resolves to a zero-length range. Re-deriving the citation from that range alone loses the line number. Exercise Reveal → Copy Reference through AppKit. Preserve the explicitly revealed `:4` until a genuine selection change. Verify the spoken line number.
- Test leading blanks, trailing spaces, emoji, combining marks, embedded fences and inert punctuation-prefixed questions. Check the receiving composer before submission. The current byte checks cannot establish how each client interprets input.

## Recommendation test

Compare the existing menu and paired flow with first-time users in counterbalanced order. Include a similar wrong destination and a collapsed paste. Ask which lines will leave, where they will go and whether the client will submit them. Then ask the person to verify A after B and finish the unrelated command.

Record first-attempt success, prediction accuracy, time to verified evidence, focus changes, requests for help and wrong-target attempts. Keep counts and timing only. Report sample size and failures. **Any unintended byte, automatic submission, incorrect citation or lost input blocks adoption.** Prefer pairing as a default only if it reduces effort without weakening comprehension or recovery. Include both split directions, small windows, full screen, native tabs, keyboard and VoiceOver. Check an ordinary terminal session with no sharing for regressions.

## One optional agent experiment

**Hypothesis.** An agent that can identify the exact missing fact will need fewer follow-ups and less private output. First test a normal CLI answer requesting only the timeout line. If a gap remains, compare an in-memory fake client on identical tasks. The experiment adds no controls to the shipping app. No service, account, network integration or additional panel.

- Offer only the confirmed text, question, evidence ID and LF line coordinates. Bind a fresh delivery ID to one approved client session and reviewed version. A printed ID grants no access. Advertise only `cite` and `request_context`.
- `cite` returns a range within that delivery. Only the human follows it. `request_context` carries a request ID and a short reason. One pending request per delivery. Acknowledge it so the agent can keep working. The person can decline or review a new selection. Never fetch the answer from the screen or type it for them.
- Decline releases zero new content. Approval creates a separately reviewed delivery linked to the request. An identical retry yields the same outcome. Reject conflicting reuse, invalid ranges, over-limit messages and stale or foreign sessions. End pending work on close or disconnect. No automatic focus or new global discovery.
- Measure correct run and line, missing facts recognized, extra bytes requested, unresolved requests and interruptions. Scripted clients establish routing only. Require evidence of a user or agent benefit before implementing a transport. Keep the plain-text path if it suffices.

## Current evidence

Use the implementation branch for continuation. The prototype and design refs below are historical comparisons. All new measurements use synthetic data on Apple silicon, macOS 27.3.1 (26C91), Xcode 27.3 (27C47), unless noted. CI pins 26.6 (17F113). The desktop was locked during the initial runs. A test-supplied key window exercises AppKit dispatch without proving foreground activation.

| Revision and configuration | Question and observation | Limit and resulting decision |
| --- | --- | --- |
| `e97befe` → `f7d36eb`, Debug | Does the original menu preserve both running jobs? Three baseline tests passed. The new interactive zsh and raw reader test passed in both split directions. The shell recorded `echo private-xx` plus Return across Ask. The second child recorded exactly the preview in one bracketed paste, with no Return. Six independent stale menu cases rejected replacement by exec, changed focus, draft close, history, unbracketed mode and a busy writer. The two tests took 4.295 s together. | The first busy test counted the earlier input byte after a decoder event drained it. Verifying that byte before recovery and checking the final sentinel independently ruled out a retry. Keep the original menu as the comparison. Next exercise simultaneous real clients. |
| `29347ad`, Debug, original menu | Do the real clients behave the same way? Claude Code 2.1.337 passed in 2.626 s, including a second native tab. Codex 0.173.0 passed both smokes in 4.766 s, including the login project in 1.469 s. Both launched in the right split before capture. Both accepted only the requested lines, required a separate Return and revealed “retry later” after the left pane redrew. The Codex source closed while the response was paused. | Fixture durations include setup. They say nothing about human task time. Claude collapsed the entire seven-line paste to one label. Codex displayed both numbered lines. Neither sent a delivery acknowledgment to Moon Rabbit. Keep review available after paste and distinguish writer admission from client receipt. |
| `d74d05c`, optimized Experimental | Does prefix editing help in the actual sidebar? Median full rebuild vs prefix update in ms was 0.332 vs 0.254 at 3 lines, 1.062 vs 0.432 at 1,000 and 3.992 vs 0.490 at 10,000. All preview bytes matched. Both live split cases and all six menu races passed in the same optimized build. | Run `sharingExpandedPreviewTracksEditsInADockedDraft()` with `TEST_RUNNER_MOON_RABBIT_MEASURE_PREVIEW=1` in xcodebuild’s environment. Alternate order, discard three warmups and take the median of 15 pairs. This measures updating the text and laying out the host, excluding typing and display latency. Keep prefix editing. |

## Current implementation notes

- `c44d204` distinguishes **Paste queued** from submission and uses a bounded question or excerpt hint alongside the ID. Ask starts in the question and Share Selection starts in the excerpt. Both return to the live terminal on Escape. All 48 focused tests passed in Debug.
- `f873220` keeps one main-actor `TerminalReading` with the original controls and an optional draft in `TerminalReadingWindows.drafts`. Only standalone or detached readings require a window. Closing a reading invalidates lookup and stale copy actions before editor teardown. Native tests cover repeated detach and close, dismissal while editing, and releasing the source session.
- The combined Debug selection of 78 tests consistently lost PTY writes late in one host. In a temporary isolation test, 98 consecutive Prism launches without windows wrote and read successfully. Opening one native window per launch stalled on write 64 with only 14 descriptors open. A stack sample of that synthetic host found 64 concurrent workers in AppKit’s blocking animation loop. This observation is specific to the locked desktop. Using the project’s 48-slot Debug batches for the same 78 identifiers passed 45 tests in 9.192 s and 33 in 11.135 s. The optimized selection now uses the same partitioner and checks every result. No timeout or coverage threshold changed.
- `bc82fa7` binds review to the draft revision and observed job generation. See `Sources/Policy/SharedDraft.swift`, `Sources/SwiftTerm/PrismSharedInsertion.swift` and `Tests/TerminalDraftJobTests.swift`. Pairing work was underway during this review. Check the current pane menu, review and layout code and tests before starting another implementation.

## Verification still due

- With a locked desktop, work through `make tools`, `make lint`, `make test-policy`, `make test-moon-prism`, `make test-hosted-accessibility`, `make test-claude`, `make test-codex` and `make experimental` as available. The CLI tests require the project binaries. Use `MOON_RABBIT_CLAUDE_BIN` for the pinned executable. See [development](development.md#agent-smoke-tests). Avoid concurrent Xcode actions using the same derived data.
- With an unlocked desktop, run `make check`. An earlier run passed 170 Moon Prism tests, then `approvedQuitReopensTwoTabGroupsAndOneStandaloneWindow` timed out waiting for a key window. macOS authentication also prevented UI runner discovery. Reproduce both before attributing any failure solely to the lock. Verify `testSharedSelectionQuestionCopyAndReveal`, accessibility audit, real focus and the [VoiceOver exercise](voiceover-evaluation.md). Recheck on the CI toolchain. Coverage requirements are 95% overall and 90% per file in each project, with 100% for app policy.

## Historical checkpoints

The local refs `codex/shared-context-design` at `93ccd71` and `codex/shared-context-prototype` at `e97befe` preserve the original design and first app. View the original prompt and proposed exchange format with `git show 93ccd71:docs/shared-context.md`. For ongoing work, use the implementation branch above. The older measurements below predate the two-pane tests.

<details>
<summary>Original prototype results</summary>

## Evidence from the prototype

Local Apple silicon runs used macOS 27.3.1 and Xcode 27.3. CI pins Xcode 26.6. These figures describe one checkpoint.

| Check | Observed result | Limit |
| --- | --- | --- |
| Focused native and policy tests | 95 passed in Debug and 95 in optimized Experimental. The focused coverage report showed 1,131 of 1,136 executable lines in the 15 newly added production files. | Existing modified files and whole-repo thresholds need the aggregate run. |
| Interactive zsh | A command begun before Ask finished afterward in the original shell. The copied prompt matched only the chosen excerpt, instructions and question. | Single shell, with test-controlled input. |
| Claude Code 2.1.337 and Codex | Two final rounds, each passing the Claude test and both Codex tests. The shared flows checked paste, explicit submission and a line citation. | Real CLI binaries with isolated profiles and loopback responses. No evaluation of a live model or of simultaneous human and agent PTYs. |
| Build and quality | Lint and source checks, 153 policy tests, 220 tooling tests, four host type-check configurations, regular Release and Experimental builds and Experimental signature verification passed. | Local build. Accessibility test bundle compiled. Foreground UI remains pending. |
| Native layout | In an offscreen render the window grew from 720 × 482 to 1108 × 522 points. The terminal stayed 692 × 428 and its revision stayed at 8. The selected text passed the rendered contrast test in Aqua and Dark Aqua. | One available screen size for the geometry measurement. The screenshots contain synthetic output. |

**Prompt editing experiment.** In an optimized earlier standalone view, alternate rebuilding the expanded prompt with replacing only the question prefix. Use 3, 1,000 and 10,000 copies of the same line. Time update and layout, discard the first three iterations and take the median of 15 per method. Check the entire prompt after each edit. Paired medians in milliseconds were 0.374 vs 0.242, 1.387 vs 0.454 and 5.164 vs 0.543 respectively. Keep prefix-only editing. The docked measurement appears in Current evidence above.

</details>

## How to update this handoff

After each experiment add the commit, configuration, question, observed result, limitation and next decision. Keep accepted design changes in [shared-context.md](shared-context.md). Preserve negative findings and label unverified proposals so the next session can continue without reconstructing the chat.
