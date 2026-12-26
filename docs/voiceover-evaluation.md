# VoiceOver evaluation for Moon Rabbit

Run this pass when a change affects terminal text, focus, tab or pane controls, or accessibility announcements. Record the macOS version and build revision with the results.

1. Run `make tools` and open `MoonRabbit.xcodeproj`. Select **MoonRabbitAccessibility** and **My Mac**, then choose **Product > Run**. The window title is **Accessibility fixture** and the shell prints `fixture ready`. This scheme uses a separate app identifier and a fixture shell that echoes ordinary input.
2. Turn on VoiceOver with **⌘F5**. Use a known VoiceOver profile with cursor tracking on, Quick Nav off, and the caption panel visible. **VO–⌘–F10** toggles the caption panel. Add **Fn** if your keyboard requires it. Keep your usual VoiceOver settings if testing a real user's workflow and record the settings you used. **VO** means your configured VoiceOver modifier. [VoiceOver keyboard commands](https://support.apple.com/guide/voiceover/control-your-mac-with-keyboard-commands-vo2681/mac) · [VoiceOver general commands](https://support.apple.com/en-ae/guide/voiceover/cpvokys01/mac)
3. Relaunch the fixture before each task. Use the keyboard and VoiceOver commands throughout the task. Use **VO–Left/Right Arrow** to navigate, **VO–Shift–Down Arrow** to interact with an area, and **VO–Space** to activate a control.

| Task | Steps | Pass criteria |
| --- | --- | --- |
| Read and copy scrollback | Enter `scrollback`. Open Find with **⌘F**, search for `scrollback target 271828`, then dismiss Find with **Escape**. Read the found line with VoiceOver. Copy the selection with **⌘C**, paste with **⌘V**, and press **Return**. | VoiceOver exposes the found line after it has scrolled out of view. The fixture prints `fixture received scrollback target 271828`. |
| Switch and close split panes | Enter `left pane`, create a split with **⌘D**, then enter `right pane`. Move between panes with **⌘⇧O**, read each pane, and close the active pane with **⌘W**. Enter `surviving pane`. | VoiceOver focus follows the active pane. Each pane contains its own marker, and the surviving pane receives input immediately after close. |
| Recover from a Find error | In a split, open Find with **⌘F**. Search for `no fixture match`. Open the search field’s menu, turn on **Regular Expression**, and replace the query with `[`. Press **Return** to repeat the search. Replace the query with `review target 314159`, dismiss Find with **Escape**, and enter `after Find`. | The field is identifiable as **Find in Terminal**. VoiceOver speaks **No matches** and then **Invalid regular expression. Turn it off.** once per status change. Repeating the same search stays quiet. After dismissal, the terminal receives `after Find`. |
| Locate a waiting tab | Enter `blocked`, then open a second tab with **⌘T**. Use VoiceOver to inspect the tabs. Press **⌘⇧U** to jump to the waiting pane, then enter `idle`. | The waiting tab exposes **Needs Input**. The jump takes keyboard and VoiceOver focus to the waiting terminal. The badge clears after `idle`. |
| Return from Find to a waiting terminal | Enter `blocked`, press **⌘F**, and search for `314159`. Press **⌘⇧U**, type `reply`, and press **Return**. | VoiceOver focus follows keyboard focus back to the terminal. The Find query stays at `314159` and the fixture prints `fixture received reply` once. |
| Find a pane | Enter `blocked`, split with **⌘D**, then press **⌘⇧P**. Use VoiceOver to inspect results. Search for `no fixture match`, then replace it with `Left pane`. Press **Return** and enter `idle`. Reopen the picker and press **Escape**. | The search field is named **Search panes**. The left pane exposes its title, folder, split position, and **Needs Input**. VoiceOver speaks **No matching panes** once. Return takes focus to the left terminal. Escape returns focus to the invoking control. |

### Shared selections in Experimental Moon Rabbit

Use the **MoonRabbitExperimental** scheme for this pass. Run `printf 'before\ncache miss\nretry later\nafter\n'`. Find `retry later` with **⌘F** and dismiss Find with **Escape**. Locate **Ask About Selection** in the title bar. Activate it and verify focus moves to **Question for agent** in the same window. Type a question, press **Escape** and verify focus returns to the live terminal. Press **⌥⌘A** to return to the saved question. Inspect **Shared selection** and verify it contains only `retry later`.

Activate **Exact prompt**. Verify the expanded state and read **Exact prompt for agent**. It should contain your question, the citation instructions and the single numbered line. Collapse it and verify the prompt leaves the navigation order. Use **⌘F** to find the text or a reference and **Escape** to return to the excerpt.

With room for the window to expand, activate **Show in Terminal**. Check that VoiceOver returns to the original selection. Run `printf 'new output\n'`, return to the sidebar with **⌥⌘A** and activate the same button. Check that the status explains why the original location is unavailable and that the saved selection is unchanged. Press **⌘W** with the sidebar focused. Verify the sidebar closes and the terminal can still take input. Repeat with **⇧⌘A** and **Close Shared Selection**.

#### Check a late answer beside an unsent question

In a disposable Experimental window, open a right split with **⌘D**. In the right pane, from the checkout, run `/bin/zsh -f scripts/fixtures/shared-draft.zsh 60`. This [local reader](../scripts/fixtures/shared-draft.zsh) uses the zsh line editor and a fixed reply. It executes none of the pasted text. The last argument gives you 60 seconds to start B after you submit A. Increase it if needed. No service or sign-in is required.

1. Switch to the left pane with **⌘⇧O**. Run `printf 'private A\ncache miss\nretry later\nprivate A\n'`. Select just `cache miss` and `retry later`, including the line break between them. In Find you can enable Regular Expression, use `cache miss\nretry later` and dismiss with Escape. Check the selection with VoiceOver. Turn off Regular Expression before the later literal search.
2. Activate **Ask About Selection**. Enter `Why` and verify that **Copy for Agent** is available. Find **Draft destination**, initially **Choose Pane**, and pick **Right pane**. Without refocusing, type `?` and verify `Why?`. Read **Exact prompt** and confirm the two numbered lines. The private markers must be absent. Confirm the receiving prompt still says `Draft>`.
3. Read the hint about the question and selected output. Check that its help mentions the CLI's existing history, tools and permissions. Return in the question should focus **Insert Draft**. Check the pane name, the Space and Escape instructions and the response to another Return. Space confirms. Check that the editor contains the draft and that **Last paste** reopens it with one action. Verify the spoken prompt matches the preview after the brief confirmation disappears. Escape should return to the same CLI. Only a separate Return there should produce `Submitted A`.
4. Switch to the left pane and run `printf 'cache miss\nretry succeeded\n'`. Ask about `retry succeeded`, type `Did it recover` and wait for the answer to A. Type `?`. The answer must leave focus in B. Use **Show Terminal**, then **Show Draft**. Check that B is still unsent. Return with **Show Terminal**.
5. At `Follow-up>` type `agent-` without Return. Find the bracketed reference on the retry line, including the parentheses and full stop. Activate **Show line 2**. Listen for **Showing line 2**. The selected text must be `retry later`. Navigate to **Prompt** (accessible name **Exact prompt**) and check the original `Why?`. If you edited A after insertion, use **Last paste** instead. Escape back to the right pane and finish with `end` and Return. Expect `Follow-up intact.` Verify **Show Draft** opens the pending `Did it recover?` without another choice.

Separately, try a four-line reading with an empty last line. Use its ID followed by `:4` in the draft's Find field. Listen for **Showing line 4** even though there is no selected text to speak. With the caret unchanged, **Copy Reference** should retain `:4`. Use a disposable clipboard for this step.

#### Question one line from Keep

1. In a disposable shell run `printf 'before\nR17 FAIL cache.expiry expected=60 actual=30\nafter\n'`. Type `echo pending-` without Return, then use **Keep Visible Text** (⇧⌘K).
2. Use ⌘F, type `R17 FAIL` and press Return. Verify VoiceOver follows the selected words in the reading. Use **Edit → Ask About Selection…**. Check that focus goes to **Question for agent** in the original tab. Review **Exact prompt**. It should include `R17 FAIL` alone as line 1. Check that `before`, `after`, the unselected part of the line and the unfinished command are absent.
3. Use **Show in Kept Text**. In a split, find it in the selected-line menu. Check the search field and selected words. Copy if using a disposable clipboard. Close the reader, return to the terminal and type `z`. Verify that the command now ends in `pending-z`. Cancel it with Control-C. Nothing should have been pasted or submitted from the draft.

#### Inspect a command and ask about only one row

Use an unsplit Experimental tab with a disposable project and a test account approved for real Codex requests. The [rerun workload](shared-context-verification.md#live-responses-across-reruns) describes the input. The [foreground audit](../UITests/TerminalCodexAuditTests.swift) uses a scripted peer and checks controls without evaluating speech.

1. Choose **Window → Pair with Codex…**. Listen for the folder, what a turn read can contain and both buttons. Cancel. Verify there is still one usable shell. Repeat and accept.
2. Review the draft, listen for the destination and Space instructions, then insert. Verify the unsubmitted text against **Last paste**, then return to Codex. Only a separate Return in Codex should submit. Repeat in the same draft and ask for the recap.
3. Leave `echo pending-` in the left pane. Use **⌥⌘A** and Space. Verify VoiceOver speaks the matching run, exit, line and selected failure. Tab to **Source** and then **Next**. Listen for the passing result and the earlier failure in order. Verify **Next** leaves the tab order at the last location. Open **Source** and inspect the command and exit status. Dismiss the menu before using Escape to leave Check.
4. Press ⌘F and listen for **Find in result**. Search for an absent value. Verify “No matches” and distinguish **Find next** from **Next**. Find `AssertionError: 7 != 25` and press Return. Verify the run, line number, highlight and spoken text match the new location. Check that ⌘F retains the query and Escape returns to the reading.
5. Use **Done** and type `z`. Verify only the unfinished command changed. Reopen Check, select just the mismatch and activate **Ask About Selection**. Read **Shared selection** and **Exact prompt**. The assertion above the mismatch must be absent. Check that dictation or editing cannot insert until you review the new draft.

### Record results

For a failed or blocked task, record the last successful action, the actual VoiceOver speech or caption, and where focus ended up. Include the input method and VoiceOver settings when they affect the result. A screenshot of the caption panel can help reproduce an announcement issue. For changes to Braille output, repeat the affected tasks with the Braille panel or a refreshable display and record the device used. [Selecting text with VoiceOver](https://support.apple.com/guide/voiceover/select-text-mchlp2741/mac)

| Build revision | macOS | VoiceOver settings | Task | Pass, fail, or blocked | Observed speech and focus |
| --- | --- | --- | --- | --- | --- |
| | | | | | |
