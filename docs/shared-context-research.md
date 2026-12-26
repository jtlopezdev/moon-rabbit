# What to borrow from other terminals

**25 December 2026** · [Product decisions](shared-context.md) · [Implementation handoff](shared-context-handoff.md)

The closest comparison is **Daintree for choosing a recipient**, **Next Term for getting text into existing clients** and **korTTY for checking what leaves the terminal**. They already solve meaningful parts of the workflow. The reason to choose Moon Rabbit should be that both people and agents can verify the same small piece of evidence, ask for what is missing and keep working independently.

I reviewed published product documentation and the release source linked below. The Moon Rabbit measurements use local synthetic inputs. I did not install the competing products or measure their speed, reliability or usability. Missing documentation is weak evidence of a missing feature.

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
