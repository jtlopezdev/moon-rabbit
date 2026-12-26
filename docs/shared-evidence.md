# What Moon Rabbit should make easy

**Moon Rabbit is the terminal where humans and agents can reliably refer to the same evidence while both continue working.**

*Product direction · 25 December 2026.* The [shared context experiment](shared-context.md) tests this promise. The ordinary terminal has to earn it first.

## The moment that matters

An upload fails. You keep the output, start a second upload and begin typing a command. The agent asks how long the first retry took. The live screen now says 5 seconds. You find two lines in the kept output and share just those. The agent can now say “The server requested 25 seconds. The client retried after 7.” You can check both numbers, challenge the interpretation and finish typing.

**You could decide what to share after the second run began.** You could also have answered the question yourself. For a quick question about something still on screen, ordinary Copy works well. In [five paired Codex tasks](shared-context-research.md#does-ask-beat-ordinary-paste) both paths got every answer right.

## Where the app fits

The [ordinary terminal](using-moon-rabbit.md) and the Experimental build share the first three responsibilities. Keep, Ask and Check are Experimental.

| Need | Already aligned | Next decision |
| --- | --- | --- |
| Work | My usual shell opens immediately. Native splits give us independent jobs. Restored windows start fresh shells. | Preserve the unfinished command, scroll position and input focus. A restored layout must never restore authority to send. |
| Get my attention | The pane picker locates a job. Needs Input and Result Ready report what programs say. | Use badges for navigation. A result badge cannot establish which run succeeded. Never move focus on arrival. |
| Locate evidence | One Prism engine supplies all panes. Find and accessibility can operate on the displayed text. | Require the intended match, highlight, accessible selection, Copy, Keep and Ask to agree across resize and concurrent output. |
| Come back later | **Keep** saves a private, searchable reading without changing the clipboard. | Select one passage and use the existing Ask command. Only the new selection enters the draft. Copy still works independently. |
| Ask | A live selection goes straight to a draft. The receiving CLI stays visible for review. | Preserve omissions and preview exactly what leaves. Keep choosing, inserting and submitting distinct. Recheck the recipient at insertion. |
| Check | A valid citation returns to the frozen lines even after a rerun. | Keep the claim, qualifier and evidence together. Make the excerpt easy to find when the agent omits the link. Escape should return me to the interrupted command. Checking writes zero terminal bytes. |

Keep these as ordinary actions. There is no sequence of modes to learn. The contextual control can say **Ask** or **Show lines**. Do not add another toolbar, transcript, evidence list or permanent inspector.

## What the reference means

**The agent gets the evidence itself.** Send the selected text, local line numbers, a short reference and the question. A CLI can quote a line, explain what it inferred or ask for one missing fact without a Moon Rabbit API. The reference grants no additional access. The CLI retains its own history, tools and permissions.

**Omissions matter.** Selecting the name of one run and the exit status of another can [produce the same draft as a successful run](shared-context-research.md#where-a-correct-link-can-start-with-the-wrong-text). Start with one continuous passage per draft. Never fill in a gap or silently present separate ranges as consecutive lines. Keep ordinary Copy available.

**The person gets a way back.** An open reference names a frozen excerpt. Editing the question leaves that text alone. Keep the exact queued prompt separately. Closing the draft retires the local link. A queued paste establishes neither receipt nor execution. A valid link can still accompany a wrong answer.

**The producer knows which result it meant.** Two identical displays of `ID42` can refer to different failures. Even perfect tracking of every terminal write cannot detect a silent change behind that label. If all we have is the old text, answer from that text or say what is missing. Never follow a matching label into a newer run.

## Where the work belongs

Prism's strongest contribution here is that we can [replay the same output with a resize before or after a query](../Packages/MoonPrism/README.md#predict-an-exchange-and-test-it). The final screen can be identical while the replies differ. Use that ability in tests. Pair each case with a native check of what a person actually selects and what the recipient receives. The separate `Screen` experiments about the survival of a write do not confer that guarantee on the live terminal.

- [Moon Prism](../Packages/MoonPrism/README.md#live-sessions) owns cells, visible row lengths, concealment, wraps, reflow, history and replies. Make the same observation yield consistent text and coordinates. Preserve the difference between printed spaces and unwritten cells. A full export can include text outside the visible selection. Keep terminal semantics independent of models, permissions, processes and AppKit.
- **The macOS host** owns the frame a person saw, range conversion, gesture lifetime and focus. Apply a search result to the observation that justified it. Keep a saved reading usable after that observation expires. Revalidate any jump to a live location. Cancel a drag that would pick up replacement text.
- **The reading** owns the frozen text. The app owns the lifetime of open readings. The window owns its session and optional recipient. Keep formatting and validation pure in [Policy](../Sources/Policy/). Keep process I/O at the PTY boundary. Never persist excerpts in layout restoration or diagnostics.

## Investment order

1. **Make the first selection trustworthy.** Close the [resize and pending-draw failures](shared-context-research.md#where-a-correct-link-can-start-with-the-wrong-text) independently. Measure how often Find succeeds while output continues, including refusals and retries. A terminal that always declines under load also fails the promise. Protect typing and scrolling with matched Release tests while no reading is open. Avoid transcript scans or reference parsing on every frame.
2. **Challenge one passage.** [The Experimental build](shared-context-verification.md#ask-about-one-kept-assertion) reuses Ask from Keep. It keeps the rest of the page private and leaves the search in place. Compare it with copying a short quote and using the client's own transcript. Measure wrong-run mistakes, first-use effort and where the next key goes.
3. **Let either side question the result.** In the [native Codex trial](returned-evidence.md), a passing rerun and an earlier failure were visible alongside the reply. Selecting the one failed assertion let the person challenge the diagnosis. Reuse Ask from any reading. For an ordinary CLI, start with an exact quote, its transcript and Keep. Test **Check result** with one cooperating command only where it preserves an otherwise hidden observation from a specific run. Resolve the original or report that it expired. Defer a general protocol, output recorder and background access.

The [acceptance test](shared-context-handoff.md#recommendation-test) should include a deliberately wrong claim with a working citation. Measure the time to a **correct decision**, disclosure of unrelated text and where the next keystroke lands. Count a well-founded “I need one more line” as success. A fast answer about the wrong run fails.
