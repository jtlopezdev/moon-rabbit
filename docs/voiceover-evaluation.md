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

Activate **Agent interface**. Verify the expanded state and read **Exact prompt for agent**. It should contain your question, the citation instructions and the single numbered line. Collapse it and verify the prompt leaves the navigation order. Use **⌘F** to find the text or a reference and **Escape** to return to the excerpt.

With room for the window to expand, activate **Show in Terminal**. Check that VoiceOver returns to the original selection. Run `printf 'new output\n'`, return to the sidebar with **⌥⌘A** and activate the same button. Check that the status explains why the original location is unavailable and that the saved selection is unchanged. Press **⌘W** with the sidebar focused. Verify the sidebar closes and the terminal can still take input. Repeat with **⇧⌘A** and **Close Shared Selection**.

### Record results

For a failed or blocked task, record the last successful action, the actual VoiceOver speech or caption, and where focus ended up. Include the input method and VoiceOver settings when they affect the result. A screenshot of the caption panel can help reproduce an announcement issue. For changes to Braille output, repeat the affected tasks with the Braille panel or a refreshable display and record the device used. [Selecting text with VoiceOver](https://support.apple.com/guide/voiceover/select-text-mchlp2741/mac)

| Build revision | macOS | VoiceOver settings | Task | Pass, fail, or blocked | Observed speech and focus |
| --- | --- | --- | --- | --- | --- |
| | | | | | |
