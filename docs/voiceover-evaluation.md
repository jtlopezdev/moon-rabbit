# VoiceOver evaluation for Moon Rabbit

Run this pass when a change affects terminal text, focus, tab or pane controls, or accessibility announcements. Record the macOS version and build revision with the results.

1. Run `make tools`, then run the commands below from the repository root. The window title is **Accessibility fixture** and the shell prints `fixture ready`. This build uses a separate app identifier and the same shell as the automated accessibility tests.

   ```sh
   xcodebuild -scheme MoonRabbitAccessibility -derivedDataPath .build/voiceover build
   fixture_script=$(swift -e "$(cat UITests/TerminalAccessibilityFixture.swift)
   print(accessibilityShellScript)")
   MOON_RABBIT_ACCESSIBILITY_SCRIPT="$fixture_script" \
     '.build/voiceover/Build/Products/Accessibility/Moon Rabbit Accessibility.app/Contents/MacOS/Moon Rabbit Accessibility' \
     -terminalWorkspace '' -terminalTheme moonRabbit -ApplePersistenceIgnoreState YES
   ```

2. Turn on VoiceOver with **⌘F5**. Use a known VoiceOver profile with cursor tracking on, Quick Nav off, and the caption panel visible. **VO–⌘–F10** toggles the caption panel. Add **Fn** if your keyboard requires it. Keep your usual VoiceOver settings if testing a real user's workflow and record the settings you used. **VO** means your configured VoiceOver modifier. [VoiceOver keyboard commands](https://support.apple.com/guide/voiceover/control-your-mac-with-keyboard-commands-vo2681/mac) · [VoiceOver general commands](https://support.apple.com/en-ae/guide/voiceover/cpvokys01/mac)
3. Relaunch the fixture before each task. Use the keyboard and VoiceOver commands throughout the task. Use **VO–Left/Right Arrow** to navigate, **VO–Shift–Down Arrow** to interact with an area, and **VO–Space** to activate a control.

| Task | Steps | Pass criteria |
| --- | --- | --- |
| Read and copy scrollback | Enter `scrollback`. Open Find with **⌘F**, search for `scrollback target 271828`, then dismiss Find with **Escape**. Read the found line with VoiceOver. Copy the selection with **⌘C**, paste with **⌘V**, and press **Return**. | VoiceOver exposes the found line after it has scrolled out of view. The fixture prints `fixture received scrollback target 271828`. |
| Switch and close split panes | Enter `left pane`, create a split with **⌘D**, then enter `right pane`. Move between panes with **⌘⇧O**, read each pane, and close the active pane with **⌘W**. Enter `surviving pane`. | VoiceOver focus follows the active pane. Each pane contains its own marker, and the surviving pane receives input immediately after close. |
| Recover from a Find error | In a split, open Find with **⌘F**. Search for `no fixture match`. Open the search field’s menu, turn on **Regular Expression**, and replace the query with `[`. Press **Return** to repeat the search. Replace the query with `review target 314159`, dismiss Find with **Escape**, and enter `after Find`. | The field is identifiable as **Find in Terminal**. VoiceOver speaks **No matches** and then **Invalid regular expression**, once per status change. Repeating the same search stays quiet. After dismissal, the terminal receives `after Find`. |
| Locate a waiting tab | Enter `blocked`, then open a second tab with **⌘T**. Use VoiceOver to inspect the tabs. Press **⌘⇧U** to jump to the waiting pane, then enter `idle`. | The waiting tab exposes **Needs Input**. The jump takes keyboard and VoiceOver focus to the waiting terminal. The badge clears after `idle`. |
| Find a pane with a question | Enter `question`, split with **⌘D**, then press **⌘⇧P**. Use VoiceOver to inspect results. Search for `no fixture match`, then replace it with `Left pane`. Press **Return** and enter `idle`. Reopen the picker and press **Escape**. | The search field is named **Search panes**. The left pane exposes its title, folder, split position, **Needs Input**, and **Keep the old API field?**. VoiceOver speaks **No matching panes** once. Return takes focus to the left terminal. The question clears after `idle`. Escape returns focus to the invoking control. |
| Read the full question | Enter `long-question`, split with **⌘D**, then press **⌘⇧P**. Search for `Left pane` and select the word `pane` with **⌥⇧Left Arrow**. Press **⌘I** and read **Full question** through its last sentence. Press **Escape**, type `pane` again, then press **Return** and enter `idle`. | VoiceOver can reach the complete question, ending in **Which compatibility window should we announce?**. Escape returns focus to **Search panes** with `pane` selected inside `Left pane`. Typing `pane` replaces only that word. Return opens the waiting terminal, which prints `input acknowledged` after `idle`. |
| Return to an empty list | Enter `expiring-question`, open **Switch Pane** with **⌘⇧P**, and search for `needs input`. Press **⌘I**. Stay in the reader for 30 seconds while the fixture clears its request, then press **Escape**. Type another character in the search field. | The question remains readable while the request clears. VoiceOver speaks **No matching panes** once when focus returns to the picker. Editing the query while results remain empty stays quiet. |

For a failed or blocked task, record the last successful action, the actual VoiceOver speech or caption, and where focus ended up. Include the input method and VoiceOver settings when they affect the result. A screenshot of the caption panel can help reproduce an announcement issue. For changes to Braille output, repeat the affected tasks with the Braille panel or a refreshable display and record the device used. [Selecting text with VoiceOver](https://support.apple.com/guide/voiceover/select-text-mchlp2741/mac)

| Build revision | macOS | VoiceOver settings | Task | Pass, fail, or blocked | Observed speech and focus |
| --- | --- | --- | --- | --- | --- |
| | | | | | |
