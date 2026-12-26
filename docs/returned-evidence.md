# Let me check what the agent saw

**Experimental design trial · 25 December 2026** · [Product thesis](shared-evidence.md) · [Implementation priorities](shared-context-handoff.md)

**Give the human the same thing we give the agent.** A small piece of the original output, a way to return to it after a rerun and a way to ask about just one part. The agent can answer in ordinary language.

> Independent research from `df0299f`. These screenshots show a disposable build with a cooperating test command. The implementation does not accept or associate command results.

**Follow-up on December 26.** [Checking a real Codex command](codex-runs.md) used an explicitly paired test session and a stock command. The [native three-turn replay](shared-context-verification.md#reopen-three-repeated-turns-in-a-paired-test-window) includes repeated questions and a pending draft.

## A concrete example

You select the release rule and the name of yesterday's failing test. Codex runs a check. You rerun the suite in your own pane and see all green. Codex says the gate is still blocked. Both observations are reasonable. Which run is each of you looking at?

![A newer passing run in the live shell, an earlier failing assertion selected above the Codex explanation and the unfinished command still in place.](images/returned-evidence/result.png)

*Native prototype, 720 × 482 points. Real Codex response, synthetic suite.* [Before checking](images/returned-evidence/answer.png) · [Your original selection](images/returned-evidence/selection.png)

**One change I would make to this prototype.** Say **Check R17** before the click. The picture above explains the apparent contradiction. In the closed view the human can see R18, but the answer simply says “The gate remains blocked.” In the next experiment give both participants the same short run name up front.

1. **Check result** opens the earlier report at the first failed assertion. It shows the name of the run and the line number. The report can be scrolled independently. The reply and the current shell stay visible.
2. **Your lines** shows the original selection in the same space. **Result** switches back. **Done** or Escape returns to the interrupted command. Arrival alone changes neither focus nor scroll position.
3. **Ask About Selection** should work on a passage in either source. Start a fresh, reviewable question with the literal selection. Sending still requires a deliberate choice. Never include adjacent output, the rest of the report or another draft by implication.

**The useful part was the next question.** I reopened the result, chose Edit → Ask About Selection and asked “Does this prove a bug in the timeout code?” In two independent sessions the new draft carried exactly one row of evidence, `FAIL cache.expiry expected=60 actual=30`. The rest of the 37-line report stayed out. In both cases Codex distinguished the failed assertion from the missing specification. Here is one response.

> No, the assertion only shows that cache.expiry expected 60 but got 30. The missing fact is whether the timeout specification requires 60.

The next useful contribution could be one line of the spec from the human. Either side can narrow the question. The other can inspect the original observation and disagree. The CLI still has its own conversation history, tools and permissions. The preview describes only what Moon Rabbit will insert.

Keep the normal terminal unchanged. Offer a single result action only for an explicitly associated result. No additional column, conversation history or global inbox. The prototype temporarily replaced **Last paste** with **Check result**. Preserve access to the exact queued prompt in the draft before adopting this design.

## What real Codex did

I scored **40 real replies in 36 sessions** with Codex CLI 0.179.0. Twenty-five came from noninteractive sessions and 15 from the native app, including four follow-ups in existing conversations. The tasks and terminal output were synthetic. I excluded one earlier pilot in which a shell here-document required a temporary file in a read-only workspace. Codex asked for the missing timestamps. The corrected fixture read a prepared file. These trials cannot establish people's preferences, speed or model reliability in general.

**Fifteen fresh command-line sessions.** I crossed three synthetic jobs with five instructions. Each session ran only `./check` once in a read-only workspace. I checked the command event, returned text and exit status against the fixture. The jobs covered a 7-second wait after a 25-second request, a remaining failure in a 36-check suite and a missing outcome for R17 when R18 passed.

| Condition | What happened |
| --- | --- |
| Plain answer with the existing Ask prompt | All three cited the human excerpt. In the suite case, that excerpt named the previous failure. Only the new report showed it passing. |
| Ask for exact supporting output | All three quoted useful lines verbatim. The suite answer included the old test passing, the remaining failure and the count. A strong fallback for an ordinary CLI. |
| Number the returned report and request its reference | All three cited the report. Only one retained a reference to the human selection. In the upload answer the selected timestamps alone could not establish the requested delay. |
| Number the report without extra citation instructions | All three mentioned both IDs. One abbreviated lines 24 and 37 as a comma list. Treat that as ambiguous. |
| Add “Cite each source on its own, in full.” | All three printed separate references to both sources. The suite answer used five references. |

**Native comparison.** I ran the signed-in interactive CLI in an isolated optimized Experimental build based on `dbef8e6`. A test producer ran the synthetic check on request. It gave the CLI the result through a local pipe and let the test host retain the same lines separately. The producer's current data then changed. No answer text was used to reconstruct the saved evidence. A private pasteboard and a writer trace checked the handoff. Review queued nothing. Insertion matched the preview in one bracketed paste. Return was separate.

- In three native replies with explicit references, all eight distinct links opened the intended, fully visible passages. The next key reached the shell each time. Two windows were 720 × 482 and one was 1110 × 644.
- At 720 × 482 the suite answer occupied eight terminal rows with explicit references and six with direct quotes. In the quieter variant the producer supplied line 24, the first actual failure. The answer took three or four rows in four trials. These are independent generations with different instructions. In the short upload case all three tool lines already fit above the reply.
- In seven trials without inline IDs the same action opened the exact failure or short report. Across all ten trials with Check, switching sources and returning to work opened no new window, added no terminal input and left the private clipboard unchanged. The next key went to the original shell. The first layout moved the controls by 48 points between a two-line selection and the longer report. Sizing both readings to the taller one kept the controls at the same position in both final trials.
- Codex's own Control-T transcript initially showed the end of the suite. Page Up recovered the exact assertion, which Keep Visible Text could then preserve. The answer had moved offscreen. The advantage to test with people is seeing the old source, explanation and new run together.
- Twice Codex asked for R17's outcome. I selected just `R17 worker exit=75` between private markers and reviewed a second paste. The first follow-up asked which run passed, a question the earlier result already answered. On the stronger repeat Codex said “R17 failed with exit code 75, while R18 passed.” The second draft inherited no result, both private markers were absent and the unfinished shell command received both repeated keystrokes.

**Four fresh-session comparisons.** I gave a new Codex session the newer output via `./check` and an old local reference. Both reference-only trials asked for the missing text. Adding only the selected assertion or the three upload lines, including the separating newline, cost 40 and 51 UTF-8 bytes respectively. Both new sessions then correctly compared the two runs. A local pointer cannot supply evidence to a different conversation.

**Six fresh sessions on which run the answer describes.** I repeated the compact suite question independently for failing R17 and passing R18. Neither unlabeled report led Codex to invent a name. Appending only `run=R17` or `run=R18` to the summary still gave two answers without names. Adding “Name the run.” to the question gave two answers that named the right run. All six verdicts were correct for the report provided. One answer was particularly easy to reconcile with the live shell.

> Run R17 confirms `upload.retry` is fixed. The gate remains blocked at 35/36 because `cache.expiry` expected 60 but got 30.

Test that short instruction only when a known run exists and show it in the preview. A human should still know which report they can open if the agent omits or misstates the name. The visible label comes from the connected producer. The host checks the original binding separately. A second job may have its own R17.

### How to repeat the most revealing case

1. Select two consecutive lines, `gate: all 36 checks must pass` and `previous failure: upload.retry`. Ask “Run ./check once, nothing else. Is the old failure fixed, and is the gate clear? Identify any remaining failure. Two brief sentences.”
2. Use a disposable read-only session. Supply 36 test rows and a summary for R17. Pass `upload.retry` on row 7, fail only `cache.expiry` on row 24, report one failure on row 37 and exit 1. While waiting, show a separate passing R18 in the working shell and start typing. Change the producer's current data after delivery.
3. Compare the plain reply, “Quote the exact supporting output from ./check.” and separately numbered sources with “Cite each source on its own, in full.” For the compact prototype leave out the citation instruction and let the cooperating command identify the first failure. Also try Control-T and Page Up without changing the client.
4. Ask from that failure alone. Verify the new draft before insertion, recipient, exact bytes and separate Return. Include “Give the observation and one missing fact. No commands. Two short sentences.” Check the next keystroke in the live shell before and after this follow-up. Repeat with another run and an unsent draft.
5. For the run-name comparison change row 24 to a pass, the summary to zero failures and the exit code to 0 for R18. Run each case in a fresh read-only `codex exec` session at low reasoning effort. Compare the unlabeled output, the same report with its run name on the summary row, then that labeled report with “Name the run.” before “Two brief sentences.” Verify the command, actual output and exit code in the JSON events.

## Where the trust comes from

The prototype had one deliberately connected synthetic producer, one known request and one result. The test harness supplied that association. A normal terminal cannot deduce it from a pane title, cursor position, matching words, a printed ID or the most recent paste. A tool's exit status describes the tool. A successful log query can still return an unresolved incident.

The numbered trial precomputed expected lines and checked the actual delivery against them. Its private rerun reused an ID in a file never presented to either participant. That trial tested a frozen local copy only. In the compact trial the producer supplied the host with the actual text and an optional first failure position. Neither test established a general way to authenticate arbitrary commands or bind them to Codex conversations. The screenshots show a test-only build. Stock Codex does not supply this Moon Rabbit connection.

| Source available | Appropriate behavior |
| --- | --- |
| Ordinary CLI answer | Treat a quotation as the agent's statement. Offer normal selection, Copy, Keep and Ask. Use the CLI transcript to check the underlying output. |
| Explicitly connected result for one approved request | Offer a read-only reading with a short producer label, a particular run, bounded literal text and an optional range supplied by that producer. Keep the agent's interpretation separate. |
| Missing, conflicting or expired association | Withhold the shortcut. Preserve any already kept reading. Never fetch the latest result as a substitute. |

Moon Prism remains responsible for the terminal facts. The host owns association, presentation, lifetime and input. Only accept a bounded result from a user-approved producer for the exact request, session and run. Retire the association on closure. A result should be a reading with no ability to type, run commands or look up the rest of the session. The trial borrowed draft views for convenience. Do not give incoming evidence draft privileges in production.

Before building an integration, test one real cooperating command against direct quotation and Control-T. Include two outstanding jobs with identical names, edited questions, replies in reverse order, an incorrect claim with a valid link, secret-bearing output, closure during delivery, keyboard use and VoiceOver. Count correct decisions, time, mistaken disclosures and the next key. Keep the feature experimental until it improves that comparison without widening access.
