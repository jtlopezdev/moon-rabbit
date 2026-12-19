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
| Find the next or previous match | ⌘G or ⌘⇧G |
| Go to the previous or next marked prompt | ⌘↑ or ⌘↓ |
| Clear scrollback and keep the live screen | ⌘K |
| Save scrollback and the live screen as text | ⌘⇧S |

Right Option types symbols and accents from your Mac keyboard layout. Left Option sends Meta shortcuts to terminal programs. Either Option key works with Left Arrow, Right Arrow, or Delete for word editing.

## Shell history

Moon Rabbit opens your account’s login shell and falls back to `/bin/zsh` if the shell is unavailable. It sets `SHELL` to the path it launches.

With shell prompt markers (OSC 133), use **View > Previous Prompt** and **View > Next Prompt** to move between commands. If your shell also marks output and exit status, try **Select Last Command Output** or **Jump to Last Failed Command** in the same menu. These actions work on output still in scrollback.

- **zsh** gets prompt markers automatically in login shells started by Moon Rabbit.
- **Fish 4 or later** supplies its own markers.
- **Bash** needs the bundled hook. Run the command below in Moon Rabbit, or add it to your Bash login profile after configuring your prompt. The Bash included with macOS supports prompt navigation. Bash 4.4 and later also support output selection and failed-command history.

```bash
source "/Applications/Moon Rabbit.app/Contents/Resources/ShellIntegration/history.bash"
```

## Find and save output

Each pane keeps up to 20,000 lines of scrollback, even after its shell exits. Press **⌘F** to search. The search field’s menu has options for case, whole words, and regular expressions. Press Escape to close Find and keep the match selected.

When you’re scrolled back, choose **View > Return to Live** to see the latest output and follow new lines in the focused terminal. This keeps your selection and scrollback and sends nothing to the program. You can also use it to see the final output after the shell exits.

To save the output as text, choose **File > Export Scrollback…** before closing the pane.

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
- **Open relative paths** with Command-click. If the local shell hasn’t reported its folder, review the full path before opening it.
- **Clipboard access** requires confirmation for pastes Moon Rabbit flags as unsafe. If a program asks to read the clipboard, choose **Allow Once** to share its current contents. Programs can copy to the clipboard from the focused pane in the active window.
- **Secure Keyboard Entry** is in the Moon Rabbit menu. Turn it on to protect keystrokes from system event monitors while a terminal pane has keyboard focus. A dash means protection is suspended or a change is pending. It starts off each time you launch the app.
- **Voice input** uses the local program’s own shortcut. Allow microphone access when macOS asks. Manage access in **System Settings > Privacy & Security > Microphone**.

## Appearance and updates

Choose **View > Theme** or **View > Terminal Font** to change the colors or pick an installed monospace font. Moon Rabbit remembers both choices. Changing the font keeps each pane’s text size. The title and tab bars keep the theme background even if a terminal program changes its own colors.

If your build includes **Moon Rabbit > Check for Updates…**, you can update inside the app. It also checks in the background and asks before installing.
