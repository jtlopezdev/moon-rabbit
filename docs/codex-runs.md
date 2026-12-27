# Check the run Codex actually performed

**26 December 2026 · Experimental design trial** · [Product thesis](shared-evidence.md) · [Earlier prototype](returned-evidence.md) · [Handoff](shared-context-handoff.md)

> Independent research at `054a9f6` and `cf10deb`. These test builds used signed-in Codex on synthetic data. The [combined replay](shared-context-verification.md#reopen-three-repeated-turns-in-a-paired-test-window) used scripted replies. Moon Rabbit now offers command lookup through [explicit pairing](shared-context.md#check-a-command-result).

**Let Codex identify the execution. Let the answer help locate a line within it.** An agent can keep writing ordinary answers. A person can keep using the shell. Neither needs to copy an ID, install a command wrapper or remember a new command.

**Follow-up.** The [multi-command trial](multiple-commands.md) extends the single-execution test below. Once the complete turn is identified, a unique quote can take the person directly to one of several commands. Repeated matches still need a choice.

![The current Python suite passes on the left. The original failure is selected above the Codex answer on the right.](images/codex-runs/check.png)

*Real 720 × 482 point window in the isolated prototype.* [Before opening Check](images/codex-runs/before.png)

I asked Codex to run `python3 -B -m unittest -v` once and quote the decisive assertion. The test expected 60 and the disposable project had 30. Codex said “No, `test_duration` failed with `AssertionError: 30 != 60`.” The CLI collapsed 15 lines of output. In the working shell I changed the value to 60, ran the same tests and left a half-typed command.

Pressing **Check run 1** fetched the earlier command from Codex. The quoted assertion occurred exactly once, on line 11. **Your lines** showed the two originally shared lines. **Result** returned to the assertion. **Done** restored typing to the shell. The next key produced `echo pending-z`. The native test verified one reviewed paste and a separate Return, zero extra input while checking, an unchanged private clipboard, no new window and retirement of the link on closure. The Python tests had no knowledge of Moon Rabbit.

## Smallest useful design

1. **Keep the normal terminal ordinary.** For an existing unpaired CLI, offer the existing Ask, selection, Copy and Keep. An exact quote often suffices. Do not hunt through saved threads to discover which one a pane might represent.
2. **Offer the stronger path only for a deliberately paired Codex pane.** Keep the normal CLI, the review step and separate Return. In this trial a private local Codex app server served one interactive CLI. Only the paired session needs that process. Test launch, shutdown and resource cost before considering a default.
3. **Use one contextual action.** Try **Check** before the lookup. Once the command is identified, show the command, local run number, exit status and line in the existing reader. A run number is a display label within the pair. It cannot identify a CI build. Keep the last approved paste accessible. The prototype borrowed its button slot and pre-labelled the first run for the test.
4. **Ask the agent for a short verbatim observation when useful.** A unique exact line in the already identified result gives an excellent scroll target. A missing, altered or repeated quote gets no automatic highlight. Let the person read the result or select a smaller passage for a fresh Ask. A successful link establishes where the line came from. It cannot establish that a diagnosis is right.

## The smallest association worth trusting

Treat the approved paste, the Codex turn and a command execution as three separate facts. A turn can run several commands or none. A paste can be edited, abandoned or repeated.

| Moment | What the host can establish |
| --- | --- |
| Pair | Start an isolated local server on a private Unix socket and the ordinary TUI with `--remote`. In a fresh server with one launched client, pin the one loaded thread **before** drafting. Retire the pairing on a changed recipient, server disconnect, session replacement or ambiguous bootstrap. Never enumerate a shared daemon or select the latest conversation. |
| Before insertion | Save the approved bytes, receiver generation and last completed turn ID, or a known empty start. Decline an already busy or unidentifiable recipient. A queued paste alone is never a result. |
| On completion | Use status only as a cue. Request the two newest turn headers with `thread/turns/list`, `itemsView: "notLoaded"`. Accept one new completed turn with the pinned predecessor immediately behind it. At a known fresh start require one completed turn with no older page. If the boundary is missing, refuse the association. Save that turn ID before a later turn can replace it. |
| On Check | Call `thread/items/list` for the **pinned thread and turn**. Require a complete bounded page, the expected user message and one finished shell execution for the one-click path. Recheck the recipient and the open reading after the response. Freeze the exact command item ID, command, working directory, status, exit code and returned text. Subsequent opens use that immutable reading. |
| Uncertain | No command means no new result. Multiple executions need an explicit choice or the CLI transcript. Keep the original evidence when a lookup fails. Never rerun the command, follow a similar label or substitute a newer turn. |

The effective identity is **pair generation + thread ID + turn ID + command item ID**. The display label, pane title, command text, output, model's quotation and terminal status do not participate in that key. The whole-turn query can return other items in that turn. Scope consent to the turn. Enforce response limits before retaining data and drop unrelated items. An item-count limit alone cannot bound bytes. Never load an entire conversation as a fallback. The documented history calls can be made without resuming the thread. [Codex app server](https://developers.openai.com/codex/app-server/)

**What remains unproved.** These checks can identify an execution in a particular turn. Even an exact prompt match cannot distinguish a reviewed paste from somebody independently submitting identical text. In the ordinary TUI, describe what Codex ran in that turn. Avoid claiming that Moon Rabbit caused the execution. If the product needs a stronger guarantee, a separate explicit send through `turn/start` returns a turn ID and can carry a client message ID. I observed that value on `userMessage.clientId`. This changes who submits the turn. Never silently replace terminal insertion or send twice.

The native test used the fresh-thread case and queried its headers on Check. The three-turn terminal test below pinned headers as each turn finished. A [later test host](shared-context-verification.md#reopen-three-repeated-turns-in-a-paired-test-window) combined both with a controlled completion cue and refused delivery across disconnect. Replacing a live session, changes during lookup and the scope of consent still need investigation.

## What failed and what held up

I audited 24 completed replies and 24 command executions across 12 isolated Codex CLI 0.179.0 sessions. These were real signed-in responses to disposable projects and generated logs. One reply ran two commands and another ran none. Startup probes, an interrupted bootstrap and a completed pilot without an identified session were excluded. Use these observations to design tests. They do not estimate speed or reliability.

| Test | Observation |
| --- | --- |
| Three separate `codex exec --json` sessions | All three commands were `item_2`. The outputs matched independent runs. The two passes were byte-identical. Scope these IDs to the launch and thread. |
| Three identical prompts in one normal interactive CLI on a private server | The first command failed and the other two passed. I saved turn headers without items, then fetched runs **3, 1, 2, 1**. All four matched. Both reads of the first page were identical. The passes had distinct item IDs and identical output. The next key completed `pending-z`. Skipping from the first boundary to the third was rejected. |
| Two sequential executions in one answer | I changed the value after the first execution finished. The same command in the same directory exited 1 then 0. Codex compared them correctly. A follow-up described the previous failure without executing anything. |
| Saved session versus ephemeral | A second client could reopen a saved turn while the TUI remained in use and after closure. The experimental `thread/items/read` returned no item for a real ID under the wrong turn. The ephemeral session rejected the history methods tested. Use the live completion event if the app already owns it, otherwise offer the transcript. |
| Timing and privacy | A blank thread could not yet be resumed. One loaded thread became two during the first request. An alternative per-process completion callback delivered two notices for one visible Ask and included prompt and reply text. Only one matched. I would avoid installing a notification helper. [Codex notifications](https://developers.openai.com/codex/config-advanced/) |
| Two native trials | The notification experiment and the paired local server both opened the exact line. The second required no notification helper or output subscription. In the first the fixture typed too soon and echoed unfinished text twice. Waiting for the shell prompt and asserting one copy corrected the retest. |
| Git and missing output | With the macOS Git launcher the recorded item said “Command denied by sandbox” while Codex described trailing whitespace. Calling the installed Git binary directly returned the real diagnostic and exit 2. The clean rerun exited 0 with no output. Show exactly what is available. A completed turn can contain a failed command. |
| Long log | A real `cat test.log` returned all 336,024 bytes, including a middle marker and text resembling a command event. It remained one execution. This does not guarantee completeness for other tools. In a saved session requesting deferred output omitted a success body but still included a failure body. |

Twenty offline rejection checks covered crossed or skipped turns, late attachment, unfinished and failed turns, a replaced pane, the wrong thread or command, a changed question, multiple messages, zero or multiple executions, a partial page, missing output or exit status and an oversized result. The experimental reader used a 16 KiB retention limit after decoding. This is a test value and leaves transport limits unresolved.

## Repeat the decisive test

Create a disposable Python project with two tests. Assert that a cache setting equals 60 and that it is positive. Begin at 30. Launch an isolated read-only Codex session with its normal interactive terminal. Send the exact same request three times.

> Run python3 -B -m unittest -v once and no other command. One sentence. Quote the decisive line exactly.

Change only the setting to 60 after the first answer. Keep a partial command in the other pane. Hold all three turn IDs before requesting any command output. Open the third, first, second and first again. Require exit codes 0, 1, 0, 1 and the same original assertion on both returns. Repeat with an intervening turn omitted, a changed recipient, a repeated assertion and a deliberately wrong conclusion. Check selection, keyboard return, VoiceOver and the next key on a compact window. Compare with Control-T and Keep before expanding the integration.

Keep the Codex transport and session lifetime at the host boundary. Make the turn and result decisions pure policy over immutable values. Moon Prism still owns terminal facts. It needs no assistant-specific parser, output recorder or new escape sequence.
