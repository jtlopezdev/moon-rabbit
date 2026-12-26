# What to borrow from other terminals

**25 December 2026** · [Product thesis](shared-evidence.md) · [Product decisions](shared-context.md) · [Implementation handoff](shared-context-handoff.md)

**The case for Moon Rabbit is strongest on the second run.** A person asks about a failed upload, runs it again and sees success. The agent's reply to the failure arrives late. Can the person check what that reply actually rests on, answer one question and continue the command they were typing? The [three follow-ups](shared-context-handoff.md#ask--check-follow-ups-from-live-codex) target the remaining friction.

I reviewed published product documentation and the release source linked below. The Moon Rabbit measurements use local synthetic inputs. I did not install the competing products or measure their speed, reliability or usability. Missing documentation is weak evidence of a missing feature.

## Is this worth switching terminals for?

For a one-off explanation I would stay in the terminal I already use. Copy and paste is a credible baseline. The paired path in Moon Rabbit asks me to review, insert and submit, and the agent has to understand a reference. Those costs need to pay off when the evidence becomes hard to find.

### What already exists

| Job | Closest precedent | Consequence for Moon Rabbit |
| --- | --- | --- |
| Send selected text to an existing agent | [Daintree](https://daintree.org/docs/agents) stages text in a chosen pane without submitting. [Next Term](https://nxtrm.mishuk.me/docs/agents/) quotes terminal selections for an existing agent. [VS Code](https://code.visualstudio.com/docs/terminal/basics) exposes terminal selections to chat. | A convenient Ask action is already common. |
| Keep a source attached to a draft | OpenCode [quotes terminal text](https://github.com/anomalyco/opencode/pull/58420) and [keeps source highlights with local drafts](https://github.com/anomalyco/opencode/pull/60164). Its implementation keeps the coordinates out of the prompt and retires terminal anchors on disposal. | The agent needs a way to point back after submission, even after the original pane closes. |
| Give an agent numbered evidence | [Compozy](https://compozy.com/docs/terminal/journal-and-recordings/) quotes bounded terminal ranges as untrusted data. Its scrollback coordinates can shift as old output is discarded. | Number lines within a frozen excerpt. A live scrollback position is an optional convenience. |
| Reopen evidence from a claim | [logcat.ai](https://docs.logcat.ai/guides/log-viewer/) highlights cited log lines and restores the reader's filters. [GitHub Actions](https://docs.github.com/en/actions/how-tos/monitor-workflows/use-workflow-run-logs) offers links to individual lines in a run. | For a stored log or CI failure, an existing viewer may be better. Focus on transient local output while both terminals keep running. |
| Build it yourself | WezTerm exposes [selection text](https://wezterm.org/config/lua/window/get_selection_text_for_pane.html), [pane paste](https://wezterm.org/config/lua/pane/send_paste.html) and [actions on matched text](https://wezterm.org/config/lua/keyassignment/QuickSelectArgs.html). | A script could reproduce much of the happy path. A reason to switch would be reliable behavior under reruns, changed jobs and interrupted typing, with no setup. |

I found no documented end-to-end match in this set. Moon Rabbit keeps the selected text in memory while its draft is open. An ordinary CLI can cite a range by ID. The person can follow that citation while another draft is pending, check the older evidence, then resume typing in the same pane. Closing the draft retires its reference. The ID locates saved text. It cannot establish that the explanation follows from it or limit the CLI's existing permissions.

### What the live replies actually used

I replayed the first reply for each of 30 distinct approved prompts from four Codex trials through `SharedExcerpt` at `9beffbf` on the implementation branch. I rebuilt each prompt from its recorded question, ID and numbered lines, checked its UTF-8 bytes and compared the range resolved from the first citation with the bare excerpt ID. These 26 sessions reused two-line examples. Some ended at a clarification request. The replay measures reference resolution only.

| Series | First replies | Both lines | Just line 2 |
| --- | ---: | ---: | ---: |
| Initial upload | 7 | 6 | 1 |
| Repaint and follow-up | 10 | 8 | 2 |
| Shorter route | 4 | 4 | 0 |
| Focus and simplification | 9 | 9 | 0 |

- All 30 prompts reconstructed exactly and all first replies cited the intended excerpt. For the four conversations with two approved drafts, each ID resolved only its own excerpt even when checked in reverse order.
- **27 of 30 citations selected the entire excerpt.** For the same question about the requested delay, all five ordinary prompts yielded both lines. The three that explicitly asked for the line stating the delay yielded line 2 alone. The prompt examples themselves show `:1` and `:1-2`. This small retrospective comparison cannot isolate their effect.
- The strongest result is identifying the right run. The additional benefit of precise ranges remains open. The independent CLI's ability to ask for the missing interval already supported a complete answer. Keep that path simple.

### Does Ask beat ordinary paste?

**Leave Ask optional.** In five matched tasks, both routes got all five answers right. At 1220 × 760 the Codex transcript already contained the lines for each reported value above every reply, even after 120 new lines in the other pane. Looking only at how far the shell scrolled would give Check too much credit.

The independent reviewer ran fresh signed-in Codex CLI sessions in the optimized Experimental Xcode test host on macOS. The test used frozen 21:16 CST sources, based on `9beffbf` with pending Check layout changes. Codex CLI 0.179.0 ran read-only with `--no-alt-screen`. Native controls drove the interaction. Each pair used the same synthetic text, question and split window. Order varied. Copy used an isolated pasteboard, the terminal's Copy and Paste actions, and a separate Return. Ask used a fresh destination choice, review, insert and separate Return. During every long question, the shell printed new output before Codex answered.

| Selection and question | Later log lines | Correct answer from both | References in Ask reply |
| --- | ---: | --- | --- |
| Two lines, requested delay | 0 | 30 s | Both lines |
| Upload, no timing record | 30 | 30 s requested, actual wait unknown | Bare “line 17” only |
| Upload, recorded retry | 30 | 45 s requested, 12 s observed | Bare “line 17” and “line 24” |
| Failing test, then a different status | 30 | testDenied, expected 403, got 401, nine tests | Lines 16–18 and 27 |
| Upload, then four similar runs | 120 | 25 s requested, 7 s observed | Lines 17 and 24 |

All ten submitted messages matched the expected question and selection, including Ask's formatting. No surrounding markers, reruns or unfinished commands crossed over. The next keystroke went to the shell in every trial. Ask preserved the pasteboard and added 271 UTF-8 bytes per 30-line question. The median from Return to the CLI completion signal was 3.68 s for paste and 5.69 s for Ask. Five variable model calls per route cannot establish a speed difference. We did not time people reading, deciding or navigating.

**Two of four long Ask replies were actionable.** All five distinct links across the five Ask trials selected the right text. Selecting the bare ID after checking recovered the whole excerpt but left the reader near the last range. A fresh whole-excerpt comparison remains open.

**Measurement correction.** The reviewer's original probe read `layoutManager` from the frozen excerpt. That can switch TextKit engines and shift the text. [The controlled replay](shared-context-verification.md#keep-the-claim-and-proof-in-view) reproduced the shift. The reviewer withdrew the initial attribution of the clipped 401 at 1220 × 760 to the app. The [compact retest](#compact-windows-with-real-replies) uses TextKit 2 segments intersected with the scroll view’s document viewport.

**When the original is off screen, links can earn their keep.** In a separate pair the reviewer shortened the window to 1220 × 448 after the four-rerun reply. The source line requesting 25 s was gone from both panes. The shell now said 5 s. A Command-click showed the frozen request beside the answer. Escape restored the unfinished shell command. Another click verified the 7 s retry. With paste, Shift–Page Up in the Codex pane didn't recover the request. A fresh paste trial with a five-line wheel event there didn't move the transcript either. Five Shift–Page Ups in the shell recovered the two facts together. The clipboard still held the original, and the larger window had already shown it. This build predates `c68a831`, which routes transcript scrolling to Codex. Treat this particular scroll comparison as provisional. These counts describe the routes exercised in this CLI setup.

**Prompt experiment.** The reviewer repeated the four long Ask questions in a separate build. The only change was the citation instruction, substituting the actual excerpt ID for `{id}` in both places.

> Cite each fact as `{id}:N` or `{id}:N-M` using actual line numbers. Repeat the full ID each time.

All four replies included usable links. The change added 69 bytes. All nine links selected their intended text. One covered 15 lines. The same measurement caveat applies to visibility in this series. This was one later pass per fixture with fresh IDs. Retest before changing the default. Keep bare line numbers inert because another draft may be current.

Prioritize showing the entire cited range when it fits, especially the last line. Keep the reply and unfinished command in place. [The handoff](shared-context-handoff.md#boundary-cases) records the native regression case.

**Baseline caveat.** The experimental branch for this comparison lacked [mainline #242](https://github.com/jtlopezdev/moon-rabbit/pull/242), which added wheel reporting for Codex and Command-click web links. The five-page count above is historical. Compare Check with the updated transcript, shell history and the clipboard on one integrated build before claiming a navigation advantage.

### Compact windows with real replies

**The claim stayed readable when Check opened. Failed clicks could redirect typing.** The reviewer ran 11 fresh signed-in Codex CLI sessions on the optimized Experimental sources matching `203ce85`. Ten used a 720 × 482 window and one used 900 × 518 for the first check. The 20-line case ran entirely at 720. For 30- and 40-line cases the reviewer froze the selection at 1220 × 760, then resized before entering the question. The real shell printed 20 to 120 newer synthetic lines during each reply. All 11 messages matched exactly, the private pasteboard stayed unchanged and checking added no user input to Codex.

- **References.** Nine replies included 18 distinct addresses. Fifteen opened on the first Command-click. All 15 selected exactly the referenced text, kept the full answer visible and returned focus to the shell on Escape. Eleven fit completely. Four opened at the start of a taller range, with the end reachable by scrolling. Three inspections of Last paste matched the complete prompt, including the final character after scrolling.
- **Focus.** The three misses were a range split after the hyphen and both members of a parenthesized pair. Each moved focus to Codex. The live test restored the shell before typing. In two separate replays using the recorded replies with fresh IDs, the next test key went to the dummy recipient. Explicitly selecting the complete address and choosing Show lines worked in both.
- **Meaning.** The 40-line rollout log had a listener on 8081, a failed probe on 8080 and an HTTP 200 from a separate check. On two identical questions, one answer linked only the job header and one omitted references. Both diagnoses were correct. Asking explicitly for the lines supporting the ports and the 200 produced five references, including the pair that failed to open. Keep measuring claim support separately from address parsing. A link locates text.
- **Width.** On the same reply and the same evidence, the expected 403 at the end of lines 16–18 needed a scroll at 720, fit at 900 and 1220, then needed a scroll again at 720. The original 401 stayed visible alongside a newer 500. At 720, six wrapped rows occupied 116 points in a 102-point viewport. Test the [focus and visibility cases](shared-context-handoff.md#boundary-cases) before changing the prompt.

**Layout follow-up.** The reviewer tested two more signed-in Codex sessions on the 22:01 local layout revision committed as `28ae72b`. The same two questions produced the same answers and line ranges with new IDs. All seven checks fit, including 16–18 → 27 → 16–18 and 720 → 900 → 1220 → 720. At 720 points wide the wrapped assertion now occupied 100 of 108 points. The 119-character question fit at Review. A 157-character question still had an ellipsis, with the complete message preserved. These two trials tested layout only. [The separate focus replay](shared-context-verification.md#keep-the-next-key-in-the-typing-pane) covers the broken range and the printed pair.

### Which instruction helps an agent cite the right line?

**Keep the short instruction for now.** The signed-in Codex comparison above makes a stronger format worth retesting on long excerpts. Its effect did not carry over to a small local model. Even a correct reference can point to the wrong evidence. Keep checking which frozen lines actually support the claim.

The [standalone probe](../scripts/quality/SharedPromptProbe.swift) uses Apple's on-device `SystemLanguageModel.default`, separate from either CLI. On macOS 27.3.1, each first answer had a fresh session with no tools, greedy decoding and a 224-token output cap. All variants used the production formatter, literal numbered input and the same missing-fact instruction. Four upload tasks and three build tasks ran with three different IDs apiece. Each used five instructions, rotating order across IDs. A second pass reproduced all 105 first replies and 15 continuations exactly. Count the repeat once. These are variations on seven synthetic tasks.

| Instruction | Added bytes / local tokens | First replies with an in-range reference | What the number misses |
| --- | ---: | ---: | --- |
| Existing numeric examples | 0 / 0 | 3 of 21 | All three referenced lines 1 or 1–2 of a 30-line build. Neither line described the failure. |
| Cite the smallest supporting range | 35 / 6 | 8 of 21 | All three optional-question replies gave a range alone. |
| Use the excerpt. Ask before looking elsewhere. | 47 / 10 | 6 of 12 | Uploads only. No tools were available to test what the model would access. |
| Replace example numbers with `line` and `first-last` | 13 / 1 | 3 of 9 | Builds only. All three cited the test name. None cited the decisive 401 vs 403 on line 18. |
| Full `N` and `N-M` instruction above | 69 / 14 | 2 of 21 | 19 repeated a literal placeholder. |
| Short `N` and `N-M` instruction | 31 / 7 | 0 of 21 | 18 repeated a literal placeholder. |

Count each first answer once if it includes the supplied ID followed by a colon and an in-bounds positive line or ascending range. Count a literal `:N` separately. Check support by reading the answer against the fixture. The byte and token differences in the table were constant within each variant. Token counts are specific to this model.

**The deciding questions.** With either the existing examples or the smallest-range request, 3 of 3 answers gave the requested 30 seconds and 3 of 3 reported both attempts and HTTP 429. Neither instruction produced the required line 2 or lines 1–2 for those questions. When asked for actual elapsed time, both versions inferred 30 seconds in all three runs. None asked for the missing interval or accepted the supplied 12 seconds correctly. In contrast, [two independent Codex conversations](shared-context-verification.md#live-codex-retest) distinguished the supplied delay from the requested delay. The local experiment gives no estimate of Claude or Codex accuracy.

To repeat on a Mac with the system model available, run the probe outside the app. It takes no user input. Check `item`, `variant` and `id` together when comparing output. Different OS or model versions may change the result.

```sh
mkdir -p .build
xcrun swiftc -parse-as-library -O -swift-version 6 -warnings-as-errors \
    -strict-concurrency=complete Sources/Policy/SharedExcerpt.swift \
    scripts/quality/SharedPromptProbe.swift -o .build/shared-prompt-probe
.build/shared-prompt-probe > .build/shared-prompt-probe.jsonl
```

### Where a correct link can start with the wrong text

**25 December · independent native checks before the fixes.** The earlier long-log trials selected known text after output settled. Here I started at Find or set a native selection, then invoked the actual Ask control in a temporary test host with controlled shells and private pasteboards. The cases below reproduced on `cd65e68`. No prompt was submitted. These constructed cases tell us what can fail. Their frequency in ordinary use is unknown.

I repeated all four rows with the implementation agent's in-progress integration of `7c5a8fe` and mainline through `0e884f9` in a separate test host. All outcomes matched, including both passing controls. The drag guard, reflow and link changes were present. The two Find failures occurred before any agent interaction.

| Test | Expected | Observed |
| --- | --- | --- |
| Quiet alternate screen, 71 → 53 columns, Find Next `ID17` | `ID17` at UTF-16 offset 10 | Offset 54, `ID42` in accessibility, Copy, captured selection and Ask |
| One new line accepted before Find, presentation pending | `FAIL` or a clear refusal | `PASS` immediately, after the draw, in Copy and in Ask |
| Same search without that line, or with the draw first | `FAIL` | `FAIL` in both controls |
| Select two separated ranges from different runs | Gap remains apparent or Ask declines | Same prompt as two adjacent lines after replacing just the random ID |

**Visible row lengths (MP-10).** On a clear alternate page, put `Build log` at row 1 column 1 and `RUNNING` at column 65. On row 2 put `ID17  compile assets` at column 1 and `ID42  test` at column 45. Stop drawing. Find works wide. Narrowing hides the status. [LiveRowGrid.textRow](../Packages/MoonPrism/Sources/MoonPrism/LiveRowGrid.swift) counts 44 unwritten cells after the title that the view omits. Both selection ranges are in bounds.

In a disposable copy of the focus candidate, the MP-10 research change omitted only the unwritten suffix of the clipped slice. The same native interaction gave `ID17` throughout. Preserve printed spaces, interior gaps, masked widths and wide glyphs. Widening must recover hidden cells. A string trim would lose evidence.

I also rebuilt the separate Moon Prism research probes (`interaction-value/Captured.swift` and `Explore.swift`, optimized Swift 6 with whole-module optimization). The recorded 100 → 80 → 100 column table yielded `ID17 → ID42 → ID17` at both `28ae72b` and `bc5496f`. Of 2,801 generated alternate-page prefixes per build, 180 placed the match outside the reading and 187 selected its neighbor. The trial changed those counts to zero. The 2,801 primary-page controls passed throughout. [Mainline #247](https://github.com/jtlopezdev/moon-rabbit/pull/247) guards a drag across a redraw. The package and Find document were unchanged between `bc5496f` and that merge.

**One search, one observation (MP-08).** At 26 rows, print `FAIL one`, `PASS two` and 25 lines of `busy`, joined by CRLF without a final newline. With the child quiet, deliver CRLF and `tick` through the intake callback and invoke Find Next before yielding for the draw. [Find](../Sources/SwiftTerm/PrismFind.swift) uses a scroll distance from the last presentation. The [session](../Sources/SwiftTerm/PrismSession.swift) applies it to a newer document. Both the range and the selected text can look valid. Bind search, movement and presentation to the same observation. A revision check alone cannot fix MP-10.

**Missing boundaries.** Compare selecting all of `run A\nexit 0` with using the accessibility setter to select only `run A` and `exit 0` in `run A\nexit 1\nPRIVATE_482\nrun B\nexit 0`. Both prompts numbered these 1 and 2. Both references resolved as one range. Neither touched the clipboard or recipient. The omitted text stayed private, but the agent cannot tell which run exited successfully. Check omissions before [joining the ranges](../Sources/SwiftTerm/PrismViewReading.swift). Keep normal Copy intact.

**Keep first, Ask later.** Keep Visible Text preserved `ID42  retry after 25s` between private markers. After the alternate screen changed to 5 s, the old line was gone from live export. Reader Find and Copy recovered it. Ask was disabled. A disposable prototype enabled the existing menu action on one selected passage. Only the old line entered the draft. The reference still resolved after the original reader closed and expired with the draft. Zero recipient writes, clipboard unchanged. It cost another window. Test reuse of the existing reader before adopting this.

**Focus retest.** On the focus candidate based on `28ae72b`, I replayed two previously captured Codex replies at 720 × 482 with fresh local references and a dummy recipient. Both halves of a broken range kept shell focus. Selecting the complete reference opened the correct lines. Each member of the printed pair opened a reader. The next `z` reached the shell in both trials. The dummy terminals received no bytes. No new model calls were involved.

See [integrated verification](shared-context-verification.md#follow-a-selection-through-find-copy-keep-and-ask) for the new baseline and the corrective work.

### A test that could change the decision

A [workplace study of 11 developers](https://arxiv.org/abs/2610.33588) observed substantial time spent prompting and checking responses. A [question-answering experiment](https://arxiv.org/abs/2501.01303) found that even random citations increased reported trust. Neither study tested this terminal. Count unsupported claims people catch, alongside the time and effort to check them.

Compare ordinary copy and paste with scrollback, reopening a whole saved excerpt, and following a cited range. Give each person equivalent tasks in varied order and use the same scripted answers across conditions. Include a short one-off question, then two similar 30-line runs with different delays. Let B arrive before the reply to A. Mix correct answers with a valid citation beside the false claim that the client waited as long as the server requested.

Record correct run, recognition of the unsupported claim, time to a correct decision, and where the next keystroke lands. Check what participants think was shared. If whole excerpts work just as well, keep line syntax secondary. If ordinary paste works just as well on the rerun too, keep this an optional convenience. A wrong recipient, unintended submission or lost input still fails the [existing acceptance test](shared-context-handoff.md#two-run-acceptance-test).

## Where the details change the design

### Daintree checks the kind of destination twice

The [agent guide](https://daintree.org/docs/agents) describes picking another pane without using the clipboard. Its [v0.55.0 picker](https://github.com/daintreehq/daintree/blob/v0.55.0/src/hooks/useSendToAgentPalette.ts#L321-L354) rechecks whether that pane still accepts the offered operation. A composer can accept a draft. A shell can take a paste. If an agent exits while the picker is open, the change of operation cancels the action. The [draft service](https://github.com/daintreehq/daintree/blob/v0.55.0/src/services/agentHandoff/agentDraft.ts#L80-L135) gives reasons for refusal and names the destination on success.

**Adopt** a visible receiver and a final check of both identity and operation. **Go further** by giving a review one use. A second click, delayed menu action, pane replacement or edit followed by undo cannot reuse it. A repeated intentional transfer starts a new review. Keep normal terminal keystrokes independent of this rule.

[Daintree Decisions](https://daintree.org/docs/decisions) also lets an agent ask a question asynchronously and routes the answer back to the originating run. That is a stronger comparison than a selection menu. Test one unanswered request per delivery in a fake client, with a decline path and no automatic restart or typing into a client. A foreground process can host several conversations. Its identity alone cannot prove which one asked.

### Next Term accounts for the receiving CLI

[Next Term](https://nxtrm.mishuk.me/docs/agents/) quotes terminal output, stages it without Return and can choose a recently used agent. Its [v1.1.5 formatter](https://github.com/MishukAdhikari/next-term/blob/v1.1.5/Sources/NextTermCore/AgentPrompt.swift#L138-L206) handles embedded fences and leading command characters. Its [tests](https://github.com/MishukAdhikari/next-term/blob/v1.1.5/Tests/NextTermCoreTests/AgentPromptTests.swift#L80-L114) exercise difficult pasted text. Quoting also trims outer blank lines and trailing spaces.

**Adopt** client-specific acceptance tests. **Keep** one literal, numbered selection across clients. Trimming a leading blank changes every citation. Never silently flatten text, switch recipients by recency or substitute a file. Verify leading slash and exclamation questions with isolated clients. Show any agreed framing in the preview before it reaches the client.

### korTTY previews the actual disclosure

[korTTY](https://kortty.app/guide/en/features/ai-assistant.html) previews masked content for its selection-based Ask action. The [v2.29.0 input policy](https://github.com/chardonnay/korTTY/blob/v2.29.0/src/main/java/de/kortty/ui/AiTextActionInput.java#L55-L80) distinguishes a deliberate selection from a recent-output summary. An oversized selection is refused whole. Its [tests](https://github.com/chardonnay/korTTY/blob/v2.29.0/src/test/java/de/kortty/ui/AiSelectionRedactionWiringTest.java#L33-L96) cover multiple disclosure paths.

**Adopt** a single reviewed representation for Copy and Insert. A future local secret warning must cover both the question and output, including subsequent edits. Offer a way to narrow the excerpt first. Any masking must be visible and produce a new excerpt with its own references. Do not imply a clean scan guarantees safety. A filename in output never attaches that file.

### Three useful interaction patterns

| Product evidence | Borrow | Moon Rabbit decision |
| --- | --- | --- |
| [HerdDog](https://neuralherd.dev/herddog/docs/agents/) can quote part of an answer into a draft and add selected terminal output to a message. | Let a person respond to one disputed claim. | A follow-up can refer to a range already shared in the same conversation. For a new recipient, preview the selected lines explicitly. Never resend the surrounding draft by implication. |
| [Warp](https://docs.warp.dev/agents/local-agents/agent-context/blocks-as-context/) distinguishes pending blocks from attached context. Commands inside an agent conversation can join the next query automatically. | Make the transition visible. | A new command or selection never changes the frozen draft. Keep the last reviewed content inspectable after the client collapses the paste. |
| [cmux](https://cmux.com/docs/api) exposes machine-readable capabilities and identifiers. Its [notifications](https://cmux.com/docs/notifications) let a person return to the relevant workspace. | Let the agent discover available operations and let the person control attention. | Scope discovery to one approved exchange. Reuse Moon Rabbit's existing Needs Input navigation. An arriving request has no right to focus a window or read a pane. |

## What the local policy actually did

An optimized Swift 6 probe used commit `bc82fa7` on macOS 27.3.1 with Xcode 27.3. It called the actual excerpt formatter, revision matcher and guarded paste preparation with simulated empty terminal-control settings. These are byte counts and policy results. The probe never opened a PTY, wrote to the clipboard or invoked an agent.

| Input with the question `Why?` | Captured UTF-8 bytes | Prompt bytes | Bytes with paste framing | Policy |
| --- | ---: | ---: | ---: | --- |
| Blank line, two sample lines and a final LF | 26 | 175 | 187 | Admit |
| `x` and LF repeated 100,000 times | 200,000 | 989,037 | 989,049 | Admit |
| Same pair repeated 110,000 times | 220,000 | 1,099,037 | 1,099,049 | Refuse |
| One line of `x` at the boundary | 1,048,445 | 1,048,564 | 1,048,576 | Admit |
| One more byte | 1,048,446 | 1,048,565 | 1,048,577 | Refuse |

- **Size.** The capture cap is insufficient to predict insertion readiness. Calculate the numbered UTF-8 size plus question and 12 framing bytes before offering insertion. Precompute the fixed portion with the excerpt. Keep authoritative validation at the writer. Reuse Ask on a narrower selection to start a smaller draft. Never truncate automatically.
- **Empty lines.** In the first sample, line 3 resolves to `retry later`. Line 4 resolves to a zero-length range. Converting that range back to a citation gives the whole ID. Preserve the explicit line address across Reveal and Copy Reference. Check the native control before claiming a UI failure.
- **Meaning.** The policy at `bc82fa7` preserves questions beginning with `/help` and `!echo test`. It admits both as ordinary paste data under these conditions. This tells us nothing about whether a particular CLI interprets them specially. Test at the composer boundary, using inert fixtures. A revised question with different UTF-8 or a reverted edit with a new revision already invalidates review.
- **Proposed prompt.** For the [two-line cache example](shared-context.md#what-an-agent-needs), I compared the same question and ID with the pinned formatter. Its prompt was 183 UTF-8 bytes. The candidate with a neutral heading and one request instruction was 185 bytes, 197 framed. The numbered evidence matched. Whether this helps an agent answer accurately remains an open experiment.

<details>
<summary>Reproduce the byte and citation checks</summary>

Run this from a Moon Rabbit checkout with the implementation history. The fixed examples describe the pinned formatter. If its framing changes, keep testing both sides of the byte boundary.

```sh
(
set -eu
dir=$(mktemp -d)
for file in SharedDraft SharedExcerpt TerminalPastePolicy; do
    git show "bc82fa7:Sources/Policy/$file.swift" > "$dir/$file.swift"
done
cd "$dir"
cat > main.swift <<'SWIFT'
import Foundation

let id = "MR7A31BFC0"
let question = "Why?"
let limit = 1_048_576
func probe(_ input: String) {
    let excerpt = SharedExcerpt(id: id, text: input)
    let prompt = excerpt.prompt(question: question)
    let bytes = TerminalPastePolicy.prepare(prompt, bracketed: true, controls: [])!.bytes
    let admitted = try? DraftDestination.paste(prompt, controls: [], limit: limit).get()
    precondition((admitted != nil) == (bytes.count <= limit))
    if let admitted { precondition(admitted == bytes) }
    print(
        "Captured: \(input.utf8.count) UTF-8 bytes, \(excerpt.lineCount) lines. Prompt: \(prompt.utf8.count). Framed: \(bytes.count). Fits: \(bytes.count <= limit)"
    )
}
let original = "\ncache miss  \nretry later\n"
let excerpt = SharedExcerpt(id: id, text: original)
let range = excerpt.range(for: id + ":3")!
print("Line 3:", (original as NSString).substring(with: range))
precondition(excerpt.lineCount == 4)
precondition((original as NSString).substring(with: range) == "retry later")
precondition(excerpt.range(for: id + ":4")?.length == 0)
precondition(excerpt.prompt(question: question).contains("2 | cache miss  \n3 | retry later\n4 | "))
print(
    "Copying the empty last line using just the resolved range:",
    excerpt.citation(for: excerpt.range(for: id + ":4")!))
probe(original)
probe(String(repeating: "x\n", count: 100_000))
probe(String(repeating: "x\n", count: 110_000))
let estimate = SharedExcerpt(id: id, text: "x").prompt(question: question).utf8.count - 1 + 12
probe(String(repeating: "x", count: limit - estimate))
probe(String(repeating: "x", count: limit - estimate + 1))
for q in ["/help", "!echo test", "Why?"] {
    let prompt = excerpt.prompt(question: q)
    print(
        "Prefix survives for \(q): \(prompt.hasPrefix(q)), eligible at paste policy:",
        TerminalPastePolicy.prepare(prompt, bracketed: true, controls: []) != nil)
}
let again = SharedExcerpt(id: "MR7A31BFC1", text: original)
precondition(again.range(for: id + ":3") == nil)
let composed = "caf\u{e9}"
let decomposed = "cafe\u{301}"
precondition(composed == decomposed && !composed.utf8.elementsEqual(decomposed.utf8))
print(
    "Literal UTF-8 test:",
    excerpt.prompt(question: composed).utf8.elementsEqual(excerpt.prompt(question: decomposed).utf8)
)

let snapshot = SharedDraft(excerpt: excerpt, question: composed, revision: 2)
precondition(!snapshot.matches(question: decomposed, revision: 2))
precondition(!snapshot.matches(question: composed, revision: 3))
print("Changed byte representation and edit-revert rejected.")
SWIFT
xcrun swiftc -swift-version 6 -warnings-as-errors -O -module-cache-path "$dir/modules" main.swift SharedDraft.swift \
    SharedExcerpt.swift TerminalPastePolicy.swift -o draft-probe
./draft-probe
)
```

</details>
