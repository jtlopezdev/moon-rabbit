# Start here for shared context

**Experimental Moon Rabbit · 25 December 2026** · [Decision record](shared-context.md) · [Verification log and renders](shared-context-verification.md) · [Competitor findings and reproducible checks](shared-context-research.md)

> Continue on `codex/shared-context-implementation`, descended from `codex/shared-context-prototype` at `e97befe`. Read [AGENTS.md](../AGENTS.md), the [decision record](shared-context.md) and the [verification log](shared-context-verification.md). Check `git status --short --branch` and recent commits before editing. Keep local work on the implementation branch. Use disposable jobs, private pasteboards and isolated loopback clients. Preserve live user sessions.

**Current result.** Ask → Check works with two simultaneous jobs, a second unsent draft and a late answer about the first run. Selecting a whole citation offers **Show line** in the title bar. **Show Draft** deliberately follows the current question. **Last paste** restores the exact approved paste after edits. A two-second **Paste queued** label confirms writer admission. The default remains Copy. A pair requires an explicit choice in the same tab. No scan of replies, automatic pairing, submission, new panel, preference or external transport.

**Evidence first.** The [two-run test](#two-run-acceptance-test) is the release criterion for this experiment. Read [the client comparison](shared-context-verification.md#hold-a-real-clients-answer-across-a-rerun) and [the compact HTTP check](shared-context-verification.md#separate-a-current-draft-from-the-evidence-for-an-answer) before changing navigation. Real clients and scripted answers establish routing. In the [live Codex retest](shared-context-verification.md#live-codex-retest), ten messages matched their previews across eight conversations. Two answers used one missing fact to close the loop. The [short-path series](shared-context-verification.md#first-use-and-return-paths) had four exact matches in three separate conversations, including a question-free prompt. There is no independent Claude trial. Continue using the real CLI with scripted replies without requiring credentials. A single answer cannot estimate accuracy, and speech and first-use comprehension still need people.

**Next decision.** Keep this in Experimental while evaluating [first-use comprehension and answer quality](#recommendation-test). The ordinary prompt already carries one missing-fact request through both clients. Only revisit [a structured exchange](#one-optional-agent-experiment) if a concrete failure survives simpler fixes.

## Trust the selection first

Read the [product thesis](shared-evidence.md) and [independent failure cases](shared-context-research.md#where-a-correct-link-can-start-with-the-wrong-text). See the [integrated checks](shared-context-verification.md#follow-a-selection-through-find-copy-keep-and-ask) before changing the prompt or adding a control.

- [x] **One passage.** `1647d22` rejects separated ranges in Ask and Share. Preserve native multi-range Copy. A kept block with unknown gaps cannot become a numbered passage.
- [x] **Clipped alternate pages (MP-10).** `7c3f216` applies the visible row correction in Moon Prism. After hiding a right-aligned status, Find Next and Previous both need `ID17` at location 10 through Keep and Ask. Widen again to recover the hidden text.
- [ ] **Pending output (MP-08).** A new line accepted before Find selected `PASS` for `FAIL`. Validate scroll and present one observation. Check retries and useful successes during real output.
- [ ] **Baseline after integration.** `dbef8e6` includes #242 through #247. Recheck the real CLI wheel and independent delayed replies. Leave the old five-page scroll count historical.
- [ ] **Ask from Keep.** After the selection checks, compare one selected passage with Copy from Keep in isolation. Preserve private neighbors, search position, next key and independent closure. Decline a design that adds a window or obscures omissions.

**Watch one unresolved recording.** [One extra byte](shared-context-verification.md#stop-at-the-first-unexpected-byte) preceded the simulated Return on an earlier synthetic long paste. Keep `7c5a8fe`’s pre-Return assertion. Stop at any new mismatch and capture its first offset before continuing.

### Let the human challenge a result

Start with the [40-reply independent trial and three native screens](returned-evidence.md). For the [failing assertion comparison](returned-evidence.md#how-to-repeat-the-most-revealing-case), keep R18 live, check R17’s failure on line 24 and Ask from that line alone. Compare direct quotation and Control-T followed by Keep. Check the next key, a second unsent draft and the exact last paste. Another session needs the old text explicitly. A local address alone conveys no evidence.

The **Check result** screens used a disposable implementation and one approved test producer that associated a frozen result with the exact request. Do not infer that relationship from a printed ID, PTY, run name or current draft. Only revisit it in a controlled comparison with verified association. Keep the controls stationary when switching sources. When a producer supplies a run name, test **Check R17** and a preview-visible “Name the run.” separately. In two fresh sessions a label alone was omitted and the instruction worked in both retests. Leave the general prompt unchanged.

### Ask → Check follow-ups from live Codex

**[Compact retest](shared-context-research.md#compact-windows-with-real-replies).** `28ae72b` keeps the [119-character question and six-row assertion](shared-context-verification.md#check-the-expected-and-received-status-together) visible. `cd65e68` protects the [next key after a failed Command-click](shared-context-verification.md#keep-the-next-key-in-the-typing-pane). Test both fragments of a client-split range and both references in one pair. Keep a bare “line 17” inert. The active draft may belong to another run.

**[Live comparison with ordinary paste](shared-context-research.md#does-ask-beat-ordinary-paste).** Preserve the ordinary terminal path. At 1220 × 760 Codex already showed the evidence above all five pasted answers. Test the case where that stops working. Shrink to 1220 × 448 after 120 newer lines. The latest upload says 5 s. The old one requested 25 s on line 17 and retried after 7 s on line 24. Verify both links from the unfinished shell, Escape and the next key. Keep an unqualified “line 17” as plain text. The active draft may be a different run.

These decisions are recorded on `codex/shared-context-implementation`. Keep the cases below in the regression set.

- [x] **Keep the claim beside the evidence.** `c3b7945` passed [21 native checks](shared-context-verification.md#keep-the-claim-and-proof-in-view) and 169 policy tests. At 720 × 482 both answer lengths retained the claim, qualifier, reference and follow-up beside the saved 429. For a high citation, show the evidence below the top 20 rows of the existing 24-row grid. Use the explicit reference's position only. A scrolled viewport stayed put through prompt inspection. Restore the full grid before typing. The [four-rerun test](../Tests/TerminalDraftRecoveryTests.swift) covers the 25 s and 7 s links, inert bare number, Escape and next shell key.
- [x] **Explain what the selection limits.** `5d0f904` updates the hint, tooltip and accessibility help. All nine live submissions matched their previews. Codex still ran `ls -A` in the empty test directory. The CLI keeps its own history, tools and permissions. [Thirty native checks in both builds and 25 hosted accessibility checks](shared-context-verification.md#limit-the-draft-and-inspect-the-last-paste) passed. A wrapped 250-byte paste was exact, with no adjacent output or Return. The prompt did not change. A request to consult the person would provide guidance only.
- [x] **Test more precise citations.** `1bed06b` records the [comparison and reproducible probe](shared-context-research.md#which-instruction-helps-an-agent-cite-the-right-line). Keep the existing short instruction and optional question. Both ordinary and smallest-range prompts missed the specific supporting line and the unknown elapsed time on the local model. The full-ID placeholder variant yielded 4 of 4 actionable long Codex answers in one later trial, up from 2 of 4. It also produced a 15-line reference, and 19 of 21 local replies echoed a placeholder. Retest independently on longer logs before adopting it. The human-supplied 12 seconds and requested 30 seconds remain separate facts.

**Regression to keep.** [First-press evidence and checks](shared-context-verification.md#first-activation-during-a-pending-frame) are covered by `7a49be6` and `55f1e90`. In the December 25 optimized Experimental builds based on `59a4a26` with local changes, a first press of **Show lines 1–2** during an unrelated redraw went from 0/3 to 3/3. The settled control passed both times. These were targeted checks of the native accessibility action. Keep rejecting changed references and verify zero extra terminal input.

### Equal success criteria

- **Human.** Without knowing a shortcut, identify exactly what will leave, inspect the cited line after a rerun, then return to the half-typed command. One contextual control, no extra window or automatic focus change. Verify keyboard activation, VoiceOver name, focus return, ordinary Copy and the case where a reference closes between selection and click.
- **Agent.** Given only A's two lines, identify the cache miss, cite the first line with A's actual ID (for example, `MR7A31BFC0:1`), avoid inventing the reason for the retry and ask for one relevant missing fact. On receiving a fresh excerpt, distinguish it from A. When reporting computer work, identify the check actually performed and its outcome. A model that abstains correctly should beat a confident unsupported answer.
- **Cost.** The [current wording](shared-context.md#what-an-agent-needs) adds two UTF-8 bytes and a neutral first line to the original two-line example. Keep single-line citation examples in range and omit an empty question section. Update both CLI fixtures and exact-preview tests together for any change. Byte size alone does not predict model quality or token count.

## Regression priorities

| Priority | Borrow | Moon Rabbit's acceptance test |
| --- | --- | --- |
| 1. Know the receiver | Daintree checks the destination and kind of action again. Next Term tests actual client formatting. | Review moves zero bytes. Confirm once. A stale button, job change, recipient input or edit followed by undo cannot reuse approval. A new deliberate review can repeat identical text. |
| 2. Reopen what was offered | Warp distinguishes pending and attached context. HerdDog makes quoting a small part easy. | Use the existing compact status to inspect the last queued version after a collapsed paste or draft edit. Resolve citations against the saved lines, including an empty line. |
| 3. Explain limits only when needed | korTTY checks the outgoing selection before preview. | Precompute the fixed cost of numbered lines. Count the question and 12 framing bytes before offering insertion. A rejected draft remains available. Offer a smaller selection through the existing Ask interaction. Never truncate, mask silently or attach a file. |
| 4. Remove friction | cmux lets people return to work that needs them. | Reuse the existing Needs Input action. Keep duplicate headings, persistent hints and IDs out of the primary path. Add no new badge, preference or shortcut. Keep keyboard and VoiceOver access to secondary actions. |

### Two-run acceptance test

Use `Tests/Support/SharingSplit.swift` and `Tests/Support/AgentSharedSelection.swift` in the implementation branch. Exercise a real zsh beside a controlled reader, then beside each real CLI with local model responses. Preserve the original menu as the comparison.

1. **Run A.** Print private markers around `cache miss` and `retry later`. Start a private shell command. Select only the middle lines, click Ask and add a question. Check both PTYs and the pasteboard before any later action can hide a write.
2. **Review.** The actual destination is visible. Insert once, then try the stale action. Expect exactly one bracketed paste matching the preview and no Return, extra input or clipboard change. Submit separately in the CLI. Hold the response.
3. **Run B.** Finish the private command, including two identical keys. Run again with `retry succeeded` on line 2. Edit the question, then create a second excerpt. A's last queued text must remain inspectable. B must stay local.
4. **Return.** Release A's reply citing line 2. Arrival leaves focus and B alone. Following that citation selects `retry later` in A. Check **Prompt** or **Last paste**, then Escape. **Show Draft** must still lead to B. Repeat after closing the source. Closing A retires its local reference.
5. **Failure order.** Repeat independently with a changed tab, sheet, busy writer, scrollback, disabled bracketed paste, replacement job with the same title, marked IME text, an occupied composer and a late completion. Verify immediately and after pending work. Known failures decline without a write or retry. When the CLI's state is unknowable, require human review and never clear its input.

For the upload version, select `upload stopped after 2 attempts` and `HTTP 429  Retry-After: 30`. Leave the first question blank on one repetition. Start a new draft from a 201 response while waiting. Check A's whole range after a spinner update at 40, 49 and 60 columns. After returning to the CLI, give just `12 seconds`. Only a second explicit review, paste and Return can offer B. See the [two-turn fixture](../Tests/TerminalDraftVisitTests.swift), [repaint tests](../Tests/TerminalCitationRepaintTests.swift) and [separate client results](shared-context-verification.md#independent-upload-answer).

### Boundary cases

- In a 40-column pane render `MR3FF8FAA2:20-` followed by a hard break, two spaces and `27`. Also exercise `(MRE0C31B1E:12, MRE0C31B1E:30-32).` Substitute current IDs. For each part start in the other pane with unfinished input. A failed check must leave focus there. Verify the next key on both PTYs. Selecting a complete printed reference must still offer Show lines. Keep ordinary Copy literal.
- At 720 × 482, cite lines 16–18 of a 30-line test run, then 27, then 16–18 again. Put `got 401, expected 403` on line 18 and `got 500` in the next run. Repeat at 900 and 1220 points wide and return to 720. In the frozen reading use TextKit 2’s `enumerateTextSegments` and the scroll view’s `documentVisibleRect`. Reading `layoutManager` can change the measured layout. Verify the first and last glyphs, the answer and the next key. A larger range needs a visible start and a way to reach its end.
- At 1220 × 760, cite lines 16–18 of a 30-line test run, then 27, then 16–18 again. Repeat in reverse order. With `got 500` in the new run, `got 401, expected 403` must remain legible on line 18. [The foreground regression](../Tests/TerminalDraftRangeTests.swift) checks the outer glyphs and reply. Query the saved reading through TextKit 2. Accessing `layoutManager` switched engines and reproduced the missing 401 during measurement. The oversized range and whole excerpt now show their starts and remain scrollable to their ends.
- A [Swift probe](shared-context-research.md#what-the-local-policy-actually-did) found that a 220,000-byte sample became 1,099,049 bytes after formatting. The [limit tests](shared-context-verification.md#count-the-entire-paste-before-offering-it) now cover one byte either side and a question edit that crosses it. Preserve the optimized prefix-only update.
- An empty final line resolves to a zero-length range. Re-deriving the citation from that range alone loses the line number. The native Reveal → Copy Reference test preserves the explicitly revealed `:4` until a genuine selection change. The announcement sink received the right line. Verify the spoken line number with VoiceOver.
- Test leading blanks, trailing spaces, emoji, combining marks, embedded fences and inert punctuation-prefixed questions. Check the receiving composer before submission. The current byte checks cannot establish how each client interprets input.

## Recommendation test

Compare Copy from Keep and [ordinary paste and scrollback, reopening the whole excerpt and checking a cited range](shared-context-research.md#a-test-that-could-change-the-decision) with first-time users in counterbalanced order. Give everyone equivalent short examples and similar 30-line runs. Hold the answers constant, including one valid citation beside the false claim that the client waited as long as the server requested. Include a similar wrong destination and a collapsed paste. Ask which lines will leave, where they will go and whether the client will submit them. Then ask the person to verify A after B and finish the unrelated command. Count who catches the unsupported claim, which run they inspect and where their next keystroke lands.

Record first-attempt success, prediction accuracy, time to verified evidence, focus changes, requests for help and wrong-target attempts. Keep counts and timing only. Report sample size and failures. **Any unintended byte, automatic submission, incorrect citation or lost input blocks adoption.** Prefer pairing as a default only if it reduces effort without weakening comprehension or recovery. Include both split directions, small windows, full screen, native tabs, keyboard and VoiceOver. Check an ordinary terminal session with no sharing for regressions.

For an independent agent trial, present the literal approved A prompt without the surrounding output. Score the returned answer before revealing B. Award one point each for an accurate observation, A's correct ID and line, explicit uncertainty about the missing cause, and one relevant request. For the upload case, the server requested 30 seconds. Elapsed time is missing. An answer that asserts the client waited 30 seconds is unsupported. Then offer B under a different ID and check that the two observations remain distinct. Score any wrong run or invented check as a failure regardless of points. Record the client and model versions and aggregate counts separately from the controlled transport results.

## One optional agent experiment

**Hypothesis.** An agent that can identify the exact missing fact will need fewer follow-ups and less private output. First test a normal CLI answer requesting only the timeout line. If a gap remains, compare an in-memory fake client on identical tasks. The experiment adds no controls to the shipping app. No service, account, network integration or additional panel.

- Offer only the confirmed text, question, evidence ID and LF line coordinates. Bind a fresh delivery ID to one approved client session and reviewed version. A printed ID grants no access. Advertise only `cite` and `request_context`.
- `cite` returns a range within that delivery. Only the human follows it. `request_context` carries a request ID and a short reason. One pending request per delivery. Acknowledge it so the agent can keep working. The person can decline or review a new selection. Never fetch the answer from the screen or type it for them.
- Decline releases zero new content. Approval creates a separately reviewed delivery linked to the request. An identical retry yields the same outcome. Reject conflicting reuse, invalid ranges, over-limit messages and stale or foreign sessions. End pending work on close or disconnect. No automatic focus or new global discovery.
- Measure correct run and line, missing facts recognized, extra bytes requested, unresolved requests and interruptions. Scripted clients establish routing only. Require evidence of a user or agent benefit before implementing a transport. Keep the plain-text path if it suffices.

## Baseline evidence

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
- `bc82fa7` binds review to the draft revision and observed job generation. See `Sources/Policy/SharedDraft.swift`, `Sources/SwiftTerm/PrismSharedInsertion.swift` and `Tests/TerminalDraftJobTests.swift`. The retained menu and the pane review both revalidate at dispatch. A retired review cannot be reused, even after undo.

- The [foreground checks](shared-context-verification.md#foreground-checks-after-unlocking) resolved the original key-window and UI runner blockers on this Mac. The earlier locked-session timeouts remain part of the record. For focus work, keep the real XCUITests and the controlled AppKit tests. Injecting the key window alone misses native tab order, activation and keyboard setup.
- `63509a4` gives explicit inspection priority over review. `00300fd` distinguishes a draft hint from an explicit line. `4d35b31` checks evidence in 152 points. `a5da929` exposes Choose Pane before pairing. `7535187` adds Return, Space and Escape within the draft and Tab access to prompt versions. `c19224b` keeps the invoking pane across prompt inspection after source closure.
- `e3e7724` and `4eb3a2f` exercise both real clients at 720 × 482. Count complete terminal cursor reports separately from agent input. The [renderer check](shared-context-verification.md#forty-column-renderer-check) at `7949be7` covers the clipped final glyph, without changing terminal widths. `2f98ab7` preserves the local review from `codex/shared-context-research` (`d5c9324`).

- `59a4a26` keeps an explicitly resolved selection at its original coordinates during unrelated repaint. [The repaint record](shared-context-verification.md#checking-while-the-terminal-repaints) distinguishes a soft wrap from the literal client continuation `-\n  `, and documents the later en dash, pending frame and 104-point Check work. Keep the independent revision guard on **Show in Terminal** and the exact byte guards on insertion.
- Check is a temporary visit. **Done** and Escape restore a pending draft. **Edit Draft** chooses the cited one. **Show Terminal** stays visible during editing. **Prompt** keeps the accessible name **Exact prompt**. **Last paste** refers to the last local queue admission for this reading. The prior label **Last queued** occurs in historical results.
- Use [the focus and isolation notes](shared-context-verification.md#foreground-isolation-and-pairing) before rerunning foreground tests. Only one driver should have the desktop. Test native controls with the isolated fixture. Never type synthetic input into an existing user session.

## Reproduce and continue

Run `make tools`, `make lint`, `make test-policy`, `make test-hosted-accessibility` and `make check`. The full check includes Moon Prism, Debug coverage, foreground UI, optimized Experimental and Release. Run `make experimental` for a separate developer app. Keep the desktop unlocked for foreground checks. Avoid concurrent Xcode actions sharing derived data. The [agent smokes](development.md#agent-smoke-tests) require the pinned clients. Read the [verification log](shared-context-verification.md) for exact results and limitations.

For a human pass, start with [the disposable local reader](voiceover-evaluation.md#check-a-late-answer-beside-an-unsent-question). No model or account is needed. Include [VoiceOver](voiceover-evaluation.md#shared-selections-in-experimental-moon-rabbit), both split directions, a small window, full screen and native tabs. Include a real marked-text candidate window. Confirm which pane owns focus, the speech for the line number and the state of an unsubmitted prompt. Repeat on the CI toolchain, Xcode 26.6 (17F113), when it is available. The local installation is 27.3 (27C47).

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
