# Using Moon Rabbit

[Download and install Moon Rabbit](../README.md#get-started) · [Keyboard shortcuts](#keyboard-shortcuts) · [Shell history](#shell-history) · [Ask and check a reply](#ask-about-output-and-check-a-reply) · [Badges and notifications](#badges-and-notifications)

## Open a project

Drop a folder onto Moon Rabbit’s Dock icon to open a new window there. From another terminal, use `open -a "Moon Rabbit" .` for the current folder or replace the dot with a path. A file path opens its parent folder. If Moon Rabbit can’t open a folder you explicitly requested, it reports the problem and stops before launching the shell.

Each tab holds one or two panes. New tabs and splits use the active shell’s local folder when available, falling back to your home folder. Hover over a tab to see the active pane’s folder. Right-click a tab and choose **Rename Tab…** to keep the same name as you change folders or switch panes. You can also choose **Window > Rename Tab…** for the active tab. Clear the name to restore automatic titles.

Click a terminal or its padding to focus that pane, or press **⌘⇧O** to switch panes. The triangle in the divider points toward the focused pane. A selection can stay visible in the other pane.

To resize a split without dragging the divider, choose **Window > Grow Pane** or **Window > Shrink Pane**. Both commands act on the focused pane.

To find a pane across windows, press **⌘⇧P**. You can combine search terms. For example, `review left` can find the left pane of a tab named Review. Panes that need input appear first, followed by ready results. Use the arrow keys and Return to choose a pane, or Escape to go back.

## Keyboard shortcuts

| Action | Shortcut |
| --- | --- |
| Open a window or tab | ⌘N or ⌘T |
| Select tabs 1 through 8 | ⌘1 through ⌘8 |
| Select the last tab | ⌘9 |
| Split right or below | ⌘D or ⌘⇧D |
| Focus the other pane | ⌘⇧O |
| Search all panes | ⌘⇧P |
| Jump to the next pane that needs input | ⌘⇧U |
| Close the focused pane in a split, or the tab if it has one pane | ⌘W |
| Increase, decrease, or reset text size in this pane | ⌘+ / ⌘− / ⌘0 |
| Toggle Option as Meta for text in this pane | ⌘⌥O |
| Find text in this pane | ⌘F |
| Use selected text as the search query | ⌘E |
| Find the next or previous match | ⌘G or ⌘⇧G |
| Ask about selected output | ⌘⇧A |
| Switch between the terminal and the draft or Check | ⌘⌥A |
| Copy the prompt from a draft | ⌘Return |
| Reveal the saved lines for a selected reference | ⌘⇧R |
| Scroll through earlier output | Trackpad, mouse wheel, ⇧Page Up or ⇧Page Down |
| Go to the previous or next marked prompt | ⌘↑ or ⌘↓ |
| Open a web link | ⌘-click |
| Clear scrollback and keep the live screen | ⌘K |
| Save scrollback and the live screen as text | ⌘⇧S |

Right Option types symbols and accents from your Mac keyboard layout. Left Option sends Meta shortcuts to terminal programs. Either Option key works with Left Arrow, Right Arrow, or Delete for word editing.

## Shell history

Moon Rabbit opens your account’s login shell and falls back to `/bin/zsh` if the shell is unavailable. It sets `SHELL` to the path it launches.

When your shell marks its prompts, press **⌘↑** or **⌘↓** to move between them in the focused pane. Choose **View > Jump to Last Failed Command** to revisit the most recent command with a reported failure.

Choose **View > Select Last Command Output** to select a completed command’s output. The entire output can span many screens. It must still be in scrollback or on screen, and the shell must mark the start and end on line boundaries. Use **⌘F** for shells without prompt markers.

## Find and save output

Use the trackpad or mouse wheel to scroll through the transcript in Codex. Programs that request mouse tracking can receive clicks, drags, pointer movement and scrolling at live output. Hold Shift to select text or scroll Moon Rabbit’s own history. Option-drag makes a rectangular selection. Full-screen programs have no local history on the alternate screen.

Command-click an HTTP or HTTPS address to open it in your browser. If the terminal shows a label instead of the destination, check the address in the confirmation sheet and choose **Open Link**. Return and Escape cancel.

Each pane keeps up to 20,000 lines of scrollback, even after its shell exits. Press **⌘F** to search. The search field’s menu has options for case, whole words, and regular expressions. Press Escape to close Find and keep the match selected.

When you’re scrolled back, choose **View > Return to Live** to see the latest output and follow new lines in the focused terminal. This preserves scrollback and sends nothing to the program. You can also use it to see the final output after the shell exits. A selection can stay in place while you scroll.

Drag to the top or bottom row and hold to extend a selection through earlier or later output. Release to stop. **⌘A** selects all retained text in the pane. **⌘C** copies the whole selection, including lines outside the window. The selection follows the text when you resize a window or split. It clears if the selected text is overwritten, drops out of scrollback, or gets cut off on the alternate screen.

To save the output as text, choose **File > Export Scrollback…** before closing the pane.

## Ask about output and check a reply

Select a few lines in the terminal. Click **Ask** beside the crescent in the title bar or press **⌘⇧A**. Moon Rabbit saves the selection in a local draft. New output can scroll past or replace those lines without changing the draft. Opening it leaves the clipboard and the agent’s input alone.

Add a question if you like. Expand **Exact prompt** to review the question, instructions, reference and numbered lines before sharing. If you spot anything private, select a smaller passage and ask again. To save output for later, choose **Edit > Keep Selection**. You can ask about just part of the saved text.

### Copy or insert the draft

**Copy for Agent** (⌘Return) copies the full prompt for use in any app. **⌘C** copies only the text you select.

To paste directly into a running command-line agent in a split, follow these steps.

1. Open **Choose Pane** in the draft and select the pane running the agent. The menu now shows the destination, such as **Right pane**. You can also focus the agent first and choose **Window > Use This Pane for Drafts**.
2. Click **Review Draft** or press Return in the question. Check the pane name and look for any text already at the agent’s prompt. In a short window, the draft folds away to make room for the terminal.
3. Click **Insert Draft** or press Space when that button has focus. Moon Rabbit queues one paste without pressing Return. Check the text in the agent, then press Return there to submit it.

<picture>
  <source media="(prefers-color-scheme: light)" srcset="images/shared-context/trail-insert-light.png">
  <img src="images/shared-context/trail-insert-dark.png" alt="During review, the right pane shows Insert Draft above the question, Cancel Review below it and an empty agent prompt. No text has been sent.">
</picture>

**Paste queued** briefly confirms the local paste. **Last paste** shows exactly what Moon Rabbit queued, even if you’ve edited the draft since. The agent can still change the text before submission. If the program can’t accept a bracketed paste, use **Copy for Agent** instead.

To keep editing after clicking **Review Draft**, choose **Cancel Review** in the expanded draft or **Show Draft** in the compact bar. If you started review with Return, press Escape while **Insert Draft** has focus.

**Show Terminal** uncovers the pane without discarding the question. **Show Draft** brings it back. Each new selection you ask about gets its own draft. Use the draft menu to switch between them.

### Follow a reference back to the original output

**⌘-click** a reference in the reply to reopen the saved lines. In the Trail Notes example, `MR093C4339:2-3` points to the expected and actual distances from the failed test. The terminal on the left already shows a passing run.

You can also select the reference. A magnifying glass and **Show lines 2–3** replace the crescent and **Ask** in the title bar. Click **Show lines 2–3** or press **⌘⇧R**.

<picture>
  <source media="(prefers-color-scheme: light)" srcset="images/shared-context/trail-citation-light.png">
  <img src="images/shared-context/trail-citation-dark.png" alt="The reference in the agent’s reply is selected. Show lines 2–3 appears in the top right of the window, above Last paste and Show Draft.">
</picture>

If the reply is in another app, paste the reference into **Find** (⌘F) in the matching draft and press Return.

Once the [saved lines appear](../README.md#check-a-reply-against-the-original-lines), compare them with the claim. A reference can point to the wrong lines. Press Escape to return to the terminal. In a split, **Done** also returns you to the terminal and **Edit Draft** opens the cited draft.

Keep the draft open while you need its references. **⌘W** with focus inside the draft closes it and retires its references.

### Check a command Codex ran

Choosing an existing pane as a destination doesn’t grant access to the agent’s conversation history. To inspect command results from a new Codex session, start in an unsplit tab with the Codex CLI installed.

1. Choose **Window > Pair with Codex…**. Review the folder and permissions, then choose **Open and Pair**. Codex opens in a new pane in read-only mode using your account.
2. Review and insert a draft as above. Check the pasted text. For Moon Rabbit to match the reply, Return must be your next input in Codex. If you need to edit the text, do so and use the Codex transcript for that reply.
3. Once Codex replies, choose **Check** beside **Last paste**. Use the source menu to inspect the command, exit status or your original lines. **Next** follows the quoted lines in reply order.

If Moon Rabbit can’t match the latest paste, **Check** may name an earlier run. For example, **Check Run 1** opens the first run while **Last paste** shows the newest text Moon Rabbit queued. If there’s no earlier match, **Check** stays disabled.

From the terminal, **⌘⌥A** moves to **Check** when it’s available in the compact bar. Press Space to open it. Otherwise the shortcut focuses the draft’s question. From the draft or a command result, **⌘⌥A** returns to the terminal.

Moon Rabbit checks turn IDs at review and submission. **Check** can read an entire turn, including other messages and tool output, before confirming that it matches the draft. **Window > Disconnect Drafts** ends access and leaves the CLI running. [How pairing works](shared-context.md#check-a-command-result)

## Close panes and restore windows

In a split, **⌘W** closes just the focused pane. The red window button closes the whole tab. Moon Rabbit asks before closing or quitting when it detects a foreground command, a program that replaced the login shell, a suspended job, or a tool waiting for input. If the job changes while you decide or while an export finishes, you may see another prompt.

Quit with windows open to save their sizes and positions, tab order and names, split directions and proportions, folders, and selections. Next time, Moon Rabbit fits the windows to your available displays and starts fresh shells. It uses your home folder for any missing folder. Close all windows before quitting to start with one tab next time.

If this version can’t read any windows from a saved layout, it keeps the original intact and saves your new layout separately. Closing all windows clears that separate layout. A version that can read the original uses it again.

## Badges and notifications

Moon Rabbit uses the [status reported by a program](development.md#shell-environment-and-program-status) to mark its tab and window title.

- **Needs Input** uses a rabbit-eared question bubble and takes priority. In a split, the title and badge tooltip identify the waiting pane or say **Both panes**. The badge clears when the local foreground job exits and the shell takes over. In SSH or tmux, or when the shell is already in control, the tool or shell needs to update its status.
- **Result Ready** uses an open envelope and stays visible when you switch tabs. It clears when you send input to that pane or the program changes or clears its status.
- **Bell Rang** marks an inactive pane until you view it. An unread bell also requests Dock attention once while Moon Rabbit is in the background.

Press **⌘⇧U** to cycle through waiting panes across tabs and windows. If Find has focus in the only waiting pane, the shortcut returns focus to the terminal and keeps your query. If nothing needs input, focus stays where it is.

Choose **Moon Rabbit > Enable Desktop Notifications…** to allow alerts. When the app is in the background, new questions and results can trigger an alert with the tab or folder name. Programs can also send [terminal notifications](development.md#terminal-notifications) when their pane is out of view. Click an alert to return to its pane while it’s open. Manage alerts in **System Settings > Notifications**.

## Files, clipboard, and input

- **Insert paths** with **Edit > Insert File Paths…**. Choose one or more files or folders, then choose **Insert**. Moon Rabbit quotes their paths in the focused pane and leaves the command for you to finish.
- **Drop files** from Finder or drag the floating macOS screenshot thumbnail into a pane to insert paths in drag order. Wait for the paths to appear before typing. New input cancels a pending drop. If your agent treats images as attachments, wait for the attachment to appear before sending your prompt.
- **Open local paths** with Command-click on a visible path beginning with `./`, `../` or `/` while the shell is in the foreground. Check the full destination in the confirmation sheet. Return and Escape both cancel.
- **Clipboard access** requires confirmation for ordinary multiline pastes. Programs using bracketed paste receive multiline text directly. Embedded escape sequences are rejected. If a program asks to read the clipboard, choose **Allow Once** to share its current contents. Programs can copy to the clipboard from the active pane in the key window.
- **Secure Keyboard Entry** is in the Moon Rabbit menu. Turn it on to protect keystrokes from system event monitors while a terminal pane has keyboard focus. A dash means protection is suspended or a change is pending. It starts off each time you launch the app.
- **Voice input** uses the local program’s own shortcut. Allow microphone access when macOS asks. Manage access in **System Settings > Privacy & Security > Microphone**.

## Appearance and updates

Choose **View > Theme** or **View > Terminal Font** to change the colors or pick an installed monospace font. Moon Rabbit remembers both choices. All five themes follow your Mac’s light or dark appearance. Open drafts, including those in separate windows, change colors with the terminal. You can switch themes while editing a question or reviewing a paste.

Changing the font keeps each pane’s text size. The title and tab bars keep the theme background even if a terminal program changes its own colors.

If your build includes **Moon Rabbit > Check for Updates…**, you can update inside the app. It also checks in the background and asks before installing.
