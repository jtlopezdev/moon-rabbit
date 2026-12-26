# Shared context verification log

Use the [handoff](shared-context-handoff.md) for the next check and [decision record](shared-context.md) for the intended experience. The comparison menu is at `29347ad`. The integration branch is `codex/shared-context-implementation`, descended directly from `codex/shared-context-prototype` at `e97befe`.

All checks below use disposable synthetic inputs on Apple silicon, macOS 27.3.1 (26C91), Xcode 27.3 (27C47). The pinned CI version is 26.6 (17F113). The desktop was locked. Injecting the key window for AppKit dispatch allows real controls and processes to run. It cannot verify physical activation, speech or the foreground accessibility audit. Times include test setup unless specified. No user sessions or live models were sampled.

## Choose and verify the recipient

| Checkpoint | Evidence | Decision and limits |
| --- | --- | --- |
| `bc82fa7` · Debug | 157 policy checks and 57 focused checks passed. Replacing a foreground job by exec, including a reused process group, expired the offer. Editing and reverting could not recover an earlier revision. | Keep a generation watch separate from a short-lived input target. Ordinary input between reviews must leave the chosen pane usable. |
| `f8b1357` · Debug | 14 checks including native rendering and hosted tests passed in 6.817 s. Tests exercise right and lower splits, native menu routing, change, disconnect, pane retirement, resize, failure order and a consumed button. Claude Code 2.1.337 passed in 2.873 s and both Codex 0.173.0 tests passed in 2.794 s with loopback responses. | Keep the receiving CLI visible for confirmation. The initial narrow resize left focus in a hidden terminal. The panel now collapses before that can happen. A stale button never becomes a second send. |
| `f8b1357` · optimized Experimental | 95 focused checks passed in three fresh hosts (46, 42, 7). Median rebuild vs prefix-only edit in ms was 0.415 vs 0.328 at 3 lines, 1.030 vs 0.417 at 1,000 and 3.904 vs 0.434 at 10,000. All preview bytes matched. | Keep the incremental edit. Expanding the preview to 168 points everywhere grew a standalone window by an unintended 58 points in a native test. Restrict the larger preferred height to pane review. |

Reproduce the prompt measurement by setting `TEST_RUNNER_MOON_RABBIT_MEASURE_PREVIEW=1` for `sharingExpandedPreviewTracksEditsInADockedDraft()` in an optimized Experimental test build. Alternate order, discard three warm-ups and take the median of 15 pairs. The timer includes text update and host layout. It excludes physical typing and display latency.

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
