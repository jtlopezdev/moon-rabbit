# Using Moon Rabbit

[Download and install Moon Rabbit](../README.md#get-started) · [Keyboard shortcuts](#keyboard-shortcuts) · [Shell history](#shell-history) · [Badges and notifications](#badges-and-notifications)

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
| Ask about selected output | ⇧⌘A |
| Switch between terminal and agent | ⌥⌘A |
| Find the next or previous match | ⌘G or ⌘⇧G |
| Scroll through earlier output | Trackpad, mouse wheel, ⇧Page Up or ⇧Page Down |
| Open a web link | ⌘-click |
| Clear scrollback and keep the live screen | ⌘K |
| Save scrollback and the live screen as text | ⌘⇧S |

Right Option types symbols and accents from your Mac keyboard layout. Left Option sends Meta shortcuts to terminal programs. Either Option key works with Left Arrow, Right Arrow, or Delete for word editing.

## Shell history

Moon Rabbit opens your account’s login shell and falls back to `/bin/zsh` if the shell is unavailable. It sets `SHELL` to the path it launches.

Moon Prism uses prompt markers to clear active task status. Previous Prompt, Next Prompt, Jump to Last Failed Command and Select Last Command Output are currently unavailable. Use Find to locate earlier output.

## Find and save output

Use the trackpad or mouse wheel to scroll through the transcript in Codex. Programs that request SGR mouse tracking handle scrolling themselves. Hold Shift to scroll Moon Rabbit’s own history when available. Full-screen programs have no local history on the alternate screen.

Command-click an HTTP or HTTPS address to open it in your browser. If the terminal shows a label instead of the destination, check the address in the confirmation sheet and choose **Open Link**. Return and Escape cancel.

Each pane keeps up to 20,000 lines of scrollback, even after its shell exits. Press **⌘F** to search. The search field’s menu has options for case, whole words, and regular expressions. Press Escape to close Find and keep the match selected.

When you’re scrolled back, choose **View > Return to Live** to see the latest output and follow new lines in the focused terminal. This preserves scrollback and sends nothing to the program. You can also use it to see the final output after the shell exits. Copy a selection before moving away from it. A change to the displayed text can clear it.

To save the output as text, choose **File > Export Scrollback…** before closing the pane.

## Ask about output and check a reply

Select the lines you want to share and press **⇧⌘A**. To keep output for later, choose **Edit > Keep Selection**. You can select a smaller passage in the saved text.

Add your question and open **Exact prompt** to see what the agent will receive. Use **Copy for Agent** with any app. In a split, use **Choose Pane**, **Review Draft** and **Insert Draft** to paste into a running agent. Review the paste in the other pane and press Return there when you’re ready.

⌘-click a line reference in the reply to reopen the saved lines. Escape returns you to the terminal.

To check commands Codex runs, start in an unsplit tab and choose **Window > Pair with Codex…**. Review the folder and access before continuing. **Check** beside **Last paste** can read a matching Codex turn, including other messages and tool output. Choose **Window > Disconnect Drafts** to end access. [How pairing works](shared-context.md#check-a-command-result)

## Close panes and restore windows

In a split, **⌘W** closes just the focused pane. The red window button closes the whole tab. Moon Rabbit asks before closing or quitting when it detects a foreground command, a program that replaced the login shell, a suspended job, or a tool waiting for input. If the job changes while you decide or while an export finishes, you may see another prompt.

Quit with windows open to save their sizes and positions, tab order and names, split directions and proportions, folders, and selections. Next time, Moon Rabbit fits the windows to your available displays and starts fresh shells. It uses your home folder for any missing folder. Close all windows before quitting to start with one tab next time.

If this version can’t read any windows from a saved layout, it keeps the original intact and saves your new layout separately. Closing all windows clears that separate layout. A version that can read the original uses it again.

## Badges and notifications

Moon Rabbit uses the [status reported by a program](development.md#shell-environment-and-program-status) to mark its tab and window title.

- **Needs Input** takes priority. In a split, the title and badge tooltip identify the waiting pane or say **Both panes**. The badge clears when the local foreground job exits and the shell takes over. In SSH or tmux, or when the shell is already in control, the tool or shell needs to update its status.
- **Result Ready** stays visible when you switch tabs. It clears when you send input to that pane or the program changes or clears its status.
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

Choose **View > Theme** or **View > Terminal Font** to change the colors or pick an installed monospace font. Moon Rabbit remembers both choices. Changing the font keeps each pane’s text size. The title and tab bars keep the theme background even if a terminal program changes its own colors.

If your build includes **Moon Rabbit > Check for Updates…**, you can update inside the app. It also checks in the background and asks before installing.
