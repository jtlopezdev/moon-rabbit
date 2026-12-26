# Check a claim after the next run

**Experimental trial · 26 December 2026** · [Replay data](fixtures/check-reruns.json) · [Multiple commands](multiple-commands.md) · [Implementation handoff](shared-context-handoff.md)

> Independent research at `4f6d7cc` using signed-in Codex on disposable projects. The screens below show the research build. In Moon Rabbit, [explicit pairing](shared-context.md#check-a-command-result) now opens command results. See [the implementation trials](shared-context-verification.md#check-what-codex-ran) for current behavior. Ordinary pastes grant no access to Codex turns.

**Keep Check attached to the answer. Let each observation lead back to its own source.** A recap can cite three runs without executing anything. A later pass must never replace an earlier failure. The person should be able to dispute a conclusion by selecting one row.

![The working terminal has passed. Check shows the original Replay assertion and its failure above the entire three-run answer.](images/check-reruns/replay.png)

[Before Check](images/check-reruns/answer.png) · [Next to Patch](images/check-reruns/patch.png) · [Next to Baseline](images/check-reruns/baseline.png)

## One control, several moments

In the 720 × 482 point prototype window I asked Codex about a retry bug, changed the implementation, asked it to test again, restored the bug and asked again. Then I requested a recap in reverse order. While it remained visible, I fixed the working copy and ran the tests in the left shell. All four passed. I left `echo pending-` unfinished.

| Action | What opened | Original result |
| --- | --- | --- |
| Check | Replay · tests | Row 9, `AssertionError: 7 != 25`, exit 1 |
| Next | Patch · tests | Row 5, `OK`, exit 0 |
| Next | Baseline · tests | Row 9, `AssertionError: 7 != 25`, exit 1 |
| Done | Working shell | The next key produced `echo pending-z` |

The two failures had identical commands and byte-for-byte identical output. Their turn and execution IDs differed. The existing source menu also reached **Your lines** and returned to Replay. The button row stayed still. Check wrote nothing into Codex, left the test pasteboard alone and opened no new window.

The initial reader showed the failure but clipped the expression above it. Adding nearby lines alternately still spent space on a blank row and failed the new visibility test. The successful prototype measured wrapped text with TextKit, kept the target first and fit as many nonblank neighbors as possible within two logical lines on either side. Both the expression and the mismatch were fully visible on **both** failures. This changes scrolling only. It never expands what the person shares.

## What actually located a claim

Nine fresh interactive Codex CLI 0.179.0 investigations covered a Python regression, an SQLite release gate and a retry incident across two 720-line logs. Each had four runs and two follow-ups. Some runs deliberately repeated results. I changed the files again and issued a separate terminal request before reconnecting the reader. All **54 pinned turns** returned identical items on both reads in shuffled order with different page sizes. That establishes retrieval. Finding the observation inside those records was harder.

In the first six conversations, nine of twelve recaps used short verbatim excerpts. Each of those nine had four requested observations. I scored the same 36 locations three ways against the intended run, command and row.

| Lookup for a quoted observation | Exact | Wrong run | Unresolved |
| --- | ---: | ---: | ---: |
| Unique text across the four approved runs | 12 | 0 | 24 |
| Prefer the most recent matching run | 24 | 12 | 0 |
| Use the named run, then require one literal row there | 36 | 0 | 0 |

The other three recaps had **no backtick quotes**. They were readable, but none of their twelve observations qualified for this automatic jump. In those same conversations, adding one sentence asking for the run name with a brief exact excerpt produced twelve locatable observations. These are small paired trials with an order effect. The 36/36 result applies only to the quoted sample.

In three more conversations I requested a name with each observation during the investigation. I located all 33 intended rows across the twelve working answers. Four first-turn excerpts used a filename in place of a run name. Only one approved turn existed then. The follow-ups challenged a false premise about a regression and asked for repeated results. Ten challenge excerpts and six repeated excerpts led back to the named records. One identical excerpt had a filename prefix in just one execution. Keep the original full row.

## The useful failure

In a separate release investigation, Codex queried the highest lag across **all** regions and answered a question about `sfo` with `sfo2|2|531`. All three named links could point to genuine rows. The conclusion was still wrong. Keep the command, working directory and status inspectable. Avoid a verified badge.

I gave two fresh sessions the disputed row, once alone and once with the command. Both questioned whether the evidence established a block. The command made the query's scope clearer. Both then checked the exact region and measured 400 ms, then 391 ms after a change. Their final replies ran no commands. The answers distinguished three sources.

| Source | Exact selection or output | Where Check should go |
| --- | --- | --- |
| Run 2 | `sfo\|2\|391` | New measurement |
| Run 1 | `sfo\|2\|400` | Earlier measurement at the limit |
| Your lines | `sfo2\|2\|531` | The person's original selection |

Use the existing **Ask About Selection** path on the highlighted row. Keep the command local unless deliberately included in the review. A second agent needs the selected bytes. Its own commands cannot recover an absent human selection. One answer joined two separate policy lines into a single quote. Preserve the reading and decline that jump.

## Rules for the next implementation

1. **Bind the answer separately from the evidence.** Pin the completed answering turn. Give it references only to the original selection and specific still-authorized turns in this review. Resolve a command within a pairing generation, thread ID, turn ID and command item ID. Retain its exact output row. One command can supply several observations. A recap creates no new execution.
2. **Keep access narrow.** A run name helps navigate an existing grant. It grants nothing. In two additional trials I interleaved an ordinary request between reviewed questions. I used its header as the next boundary and never fetched its items. Codex itself can still remember that conversation. Never search the entire thread or send extra terminal text. Revalidate recipient, prompt bytes, reading and lifetime before applying a result. Never fall back from an expired name to a matching row elsewhere.
3. **Make names easy to read.** Prefer an existing distinctive name. Try a stable `Run 2` in the reviewable prompt only when a comparison needs it. In one real reply Codex saved list markers `3. 2. 1.` and its terminal emitted `3. 4. 5.`. Explicit `Run 3`, `Run 2` and `Run 1` survived rendering in the companion trial. Never bind to list positions. Keep names fixed while the reading is open.
4. **Resolve only what can be shown.** On Check validate complete, bounded pages for the cited source. Match quoted text literally. For a short result such as `OK` require a whole row. Offer named choices for duplicates. Leave an unavailable observation in place and keep the other sources useful. A wrong but valid name can still lead to a genuine unrelated result. Show the source name beside the row.
5. **Keep the Mac responsive.** Keep the transport, cancellation and window lifetime in the host. Use pure policy for matches. Let Prism own the terminal. One startup probe failed before history was available. Wait for submission and bound retries. A separate observer received a close event for another thread. Compare identity before retiring the pairing.

## Repeat without a model

The [two recorded cases](fixtures/check-reruns.json) contain ordinary answers, prompts, selections, commands and outputs from disposable projects. IDs are local aliases, item numbers restart within each turn and `<work>` replaces a temporary path. Treat commands as inert data. Resolve the last answer and compare with `expected` in reading order. Rows start at one. Remove Replay's grant and confirm Baseline cannot take its place. Duplicate a row on a later page and require a choice. Close the reading between request and response and check that focus and input remain unchanged.

The audit covers **82 replies and 101 command executions in 16 sessions**, including three native runs, the failed visibility check and its passing retest. It excludes unreviewed controls and two interrupted setup or observation attempts. The native test drove the first Ask through review and Return, then sent controlled follow-ups through the real CLI. Its test harness knew the permitted turns and read all three on Check. Production consent, loading each earlier source only when visited, arbitrary prose, VoiceOver and a human speed comparison remain open. This is a design experiment.
