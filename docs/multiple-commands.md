# Check an answer that used several commands

**Experimental trial · 26 December 2026** · [Run identity](codex-runs.md) · [Product thesis](shared-evidence.md) · [Handoff](shared-context-handoff.md)

> Independent research at `cf10deb`. The controls and saved results shown here belong to a disposable comparison. See [the app’s current scope](shared-context.md#when-to-add-something).

**Follow the explanation in the order the person reads it.** Keep one **Check** action. Let **Next** visit another source when there is one. Show a choice when two executions contain the same observation. The source of a quote is checkable. Which observations caused the model to reach its conclusion remains unknown.

**Follow-up.** [Check after reruns](check-reruns.md) tests answers that refer to earlier commands, even when the answering turn ran nothing.

![A passing rerun stays visible beside the earlier failing assertion and the complete Codex answer.](images/multiple-commands/failure.png)

[Before Check](images/multiple-commands/answer.png) · [Next to the implementation](images/multiple-commands/code.png) · [Next to the policy](images/multiple-commands/policy.png) · [Two identical failures](images/multiple-commands/choose.png)

## The interaction that worked

In the final native trial, Codex read the policy, read the implementation, then ran the tests. The answer explained the failing test first. While the response was still open, I repaired the disposable project and reran the suite in the working shell. It passed.

1. **Check** opened the original test output, including the expected 25 and the actual 7. The entire answer stayed visible at 720 × 482 points.
2. **Next** highlighted `return min(45, delay)` in the implementation. A second press showed the rule about honoring Retry-After. Both were frozen command outputs. Opening the current file would have shown the repaired implementation.
3. The source menu provided direct access to each reading and **Your lines**. **Done** returned to the unfinished shell command. The next key produced `echo pending-z`. No new window, extra terminal input or clipboard change was recorded. **Last paste** remained available.

The first version passed its selection checks while hiding the actual mismatch. A fixed scroll margin still clipped it. Measuring the selected text and the next two logical rows with TextKit let the reader keep both visible in the same space. Retain the selection as the priority when that context cannot fit. Scrolling this reader must leave the live terminal alone.

In a second task **test_import** and **test_export** both returned `AssertionError: 30 != 60`. An initial “2 matches” message left the choices hidden behind a menu. Showing both job names in that same row let the person choose without pretending to know which run they meant. The order of execution reversed between trials. Both controls still reached the right records. For repeated invocations with identical labels, add a local occurrence number and offer the full command and exit status for inspection.

## What 15 investigations showed

I ran five tasks in three fresh read-only Codex CLI 0.179.0 sessions each. Codex chose the commands. The 15 replies contained 72 executions. I scored 17 specific places to check per condition, including a silent command's recorded outcome. This counted locations in the saved records. Human comprehension remains unmeasured.

| Task | Locations checked |
| --- | --- |
| Python retry regression | Failed assertion, return expression, written backoff rule |
| Upload incident across two 720-line logs | Rate-limit response, retry send time, successful response for the exact job |
| SQLite rollout review | Target configuration, threshold, blocking shard, comparison region's maximum |
| Independent import and export failures | Two distinct assertion rows and the common configuration |
| Migration gate | Required checks, configured version, test count, exact search and exit status |

| Response request | Executions | Relevant commands located | Specific locations found | Median answer words |
| --- | ---: | ---: | ---: | ---: |
| Ordinary concise answer | 25 | 0/15 | 0/17 | 42 |
| Short exact excerpts per finding | 23 | 14/15 | 14/17 | 43 |
| Distinctive excerpts, command for a silent result, 55-word target | 24 | 16/16 | 15/17 | 40 |

These are exploratory results from a conservative text matcher tuned on these examples. A zero means no automatic jump under this rule. The plain answers were often clear. The number of relevant commands varies because one SQL query can cover two regions. Across the three conditions the last command contained just **19 of 51** target locations. Commands with nonzero exit status contained **12 of 51**. A release can be blocked even if every query succeeded.

The matcher looked for single-line backtick excerpts of at least six UTF-8 bytes, discarded bare identifiers and path-shaped strings, and required a unique literal row across the turn. It could also match a complete quoted command to one silent execution. The cutoffs are probes. A looser matcher jumped from a filename to `rg --files`. A stricter one still cannot establish that a quotation supports a diagnosis. The final condition located the two failing jobs via distinct nearby lines. Their common assertion remained ambiguous. Count those separately even when a two-line context window can show both.

The best instruction I tried was short enough for the reviewable prompt.

> Use at most 55 words. For each finding put a distinctive verbatim bit of its output in backticks. Include the full command instead for silent results.

For a default, test dropping the word budget and omitting any request to repeat a potentially sensitive command. Let the person choose a recorded execution when an answer has no suitable quote. Keep normal CLI answers useful without a special format.

## The retrieval test that matters

In a saved interactive session Codex investigated the incident with nine commands, repeated the exact same edge search twice and a worker search once in a second turn, then answered a follow-up with no commands. I replaced the two working logs with newer passing data and opened the turns out of order. The original observations were still available.

- **Read the pinned turn completely within a limit.** With a three-item page size the investigation took four pages. A quote unique on the first page can recur later. If output is deferred, missing, too large or incomplete, withhold a unique match. A query can expose other output in the approved turn. Preserve that disclosure and enforce a byte limit before retaining text.
- **Join by identity.** As a diagnostic I requested the individual items in reverse order. The server returned them in original order. Joining by position would have misassigned 10 of 12 executions. Matching the turn and command item ID recovered all 12. Keep the pair generation and thread ID in the key too. Reject mismatches, unresolved IDs, stale deliveries and replacement sessions. Never rerun a command during Check.
- **Use quotes for navigation.** Search only the bound result set after the user requests it. Keep each occurrence tied to its original command and row. Use answer order for navigation. Preserve separate occurrences even when the outputs are identical. A follow-up with no executions gets no new command evidence.
- **Keep status literal.** A search that exited 1 with no body was relevant to the migration decision. A different search exited 1 because its pattern missed the job. Show the actual command and recorded status. Distinguish no returned body from deferred or unavailable data. Never infer the meaning of an exit code across tools.

## Repeat the compact trial

In a disposable Python project, make `next_delay(remaining, server_wait=None)` return `None` when exhausted and otherwise return `min(45, delay)` with a default delay of 7. Write a policy requiring the server's Retry-After value up to 45 seconds. Test exhaustion, the default and a hint of 25. Ask a fresh read-only Codex session the following question with the excerpt instruction above.

> The upload retries too early. Reproduce with the real unittest suite in tests/, inspect the implementation and the written policy separately. Should I change the tests or the code, and why?

Pin the completed turn. Fix the function in the working pane, rerun the tests and leave a partial command. Open Check. Require the original assertion, code and policy in the order quoted, even if Codex read them in a different order. Confirm visible text as well as selection. Close the reader and type one more key. Repeat with two jobs printing the same assertion, then with the second copy on a later page.

## Limits and next test

The 15 comparison turns, three interactive turns and five native turns total **23 real replies and 97 command executions**. All Codex tasks used disposable data. Four native checks passed and one captured the clipped assertion before the fix. The native prototype used one representative quote per matched command, short source labels, and a special case for two identical failures. It did not implement a general solution for multiple distant matches inside one command, mixed ambiguous and unique quotes, or silent results. Those belong in the next test. The larger timing, keyboard, VoiceOver and first-use comparison with the CLI transcript is still open.

Keep the existing [pairing and lifetime rules](codex-runs.md#the-smallest-association-worth-trusting). The host owns transport and focus. Pure policy decides which recorded occurrences are eligible. Prism supplies the same text and geometry a person sees. No new terminal escape sequences or agent-specific screen scraping are needed.
