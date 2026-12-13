# <img src="docs/images/moon-rabbit-icon.png" alt="" width="48" height="48"> Moon Rabbit

[![Latest Moon Rabbit release](https://img.shields.io/github/v/release/jtlopezdev/moon-rabbit)](https://github.com/jtlopezdev/moon-rabbit/releases/latest)
[![Quality checks on main](https://github.com/jtlopezdev/moon-rabbit/actions/workflows/quality.yml/badge.svg?branch=main&event=push)](https://github.com/jtlopezdev/moon-rabbit/actions/workflows/quality.yml?query=branch%3Amain+event%3Apush)
[![Accessibility tested in CI](https://img.shields.io/badge/Accessibility-CI%20tested-6554C0)](docs/development.md#accessibility-checks)
[![Builds Powered by GetMac](https://getmac.io/badge.svg)](https://getmac.io)

Moon Rabbit is a native Mac terminal that opens your usual shell and gives you tabs and split panes. When a coding agent reports that it needs you or has finished a task, Moon Rabbit shows **Needs Input** or **Result Ready** on its tab or in the window title.

## Download

Download Moon Rabbit from [GitHub Releases](https://github.com/jtlopezdev/moon-rabbit/releases). Open the DMG and drag **Moon Rabbit.app** onto **Applications**. For a ZIP release, unzip it and move the app to **Applications**.

You can also [build it from source](#run-locally). The current source targets Apple silicon and macOS 15 Sequoia or later. Check the release notes for the macOS requirement of each download.

If your copy has **Moon Rabbit > Check for Updates…**, you can install updates inside the app. Moon Rabbit also checks in the background and asks before installing.

![Moon Rabbit in dark mode, with a gold Result Ready star on Build, a pink Needs Input rabbit on Review, and side-by-side build and Git panes in Trail Notes.](docs/images/moon-rabbit-terminal.png)

## Work with coding agents

Run a coding agent in one pane and keep another open for your shell commands. When your agent reports that it’s waiting for you, Moon Rabbit shows **Needs Input** on the tab or in the window title. In a split, the title and tab badge tooltip identify the waiting pane, for example **Needs Input · Left pane** or **Needs Input · Both panes**.

Press **⌘⇧U** to jump to the next waiting pane across tabs and windows. If you’re searching in the only waiting pane, the shortcut returns the keyboard to the terminal and keeps your Find query. If nothing needs input, focus stays where it is.

**Result Ready** marks a task your agent reports as finished. It stays visible when you switch tabs and clears when you send input to that pane or when the program updates or clears its status. In every theme, a rabbit-eared question bubble on the tab means **Needs Input** and an open envelope means **Result Ready**.

The Dock badge counts panes that need input. Choose **Moon Rabbit > Enable Desktop Notifications…** to request permission for alerts. When the app is in the background, Moon Rabbit can send a notification with the tab or folder name for a new **Needs Input** or **Result Ready** status. Terminal programs can also send alerts when their pane is out of view. Click a notification to return to its pane while it’s open. Manage alerts in **System Settings > Notifications**.

Drop an image file or the floating macOS screenshot thumbnail into the pane to insert its path. Files from one drop appear together in drag order. Wait for the paths to appear before typing. New terminal input cancels a pending drop so its paths won't land in your next command. If your agent recognizes dropped images as attachments, wait for the attachment to appear before sending your prompt.

## Using the terminal

| To do this | Press |
| --- | --- |
| Open a second terminal side by side | ⌘D |
| Open a second terminal below the first | ⌘⇧D |
| Move keyboard focus to the other pane | ⌘⇧O |
| Search for a pane by name, folder, or attention status | ⌘⇧P |
| Close the active pane in a split | ⌘W |
| Select a tab by its position | ⌘1–⌘8 |
| Select the last tab | ⌘9 |
| Find text in the active pane’s output | ⌘F |
| Use selected terminal text as the Find query | ⌘E |
| Jump to the previous or next marked shell prompt | ⌘↑ / ⌘↓ |
| Clear the focused pane’s scrollback and keep its live screen | ⌘K |
| Export the focused pane’s scrollback and screen to a text file | ⌘⇧S |

- **Tabs and panes.** New tabs and splits start in the active shell’s folder when Moon Rabbit can find it, or your home folder otherwise. The window’s close button closes the whole tab.
- **Opening a folder.** Drop a folder onto Moon Rabbit’s Dock icon or run `open -a "Moon Rabbit" /path/to/folder` to start a shell there in a new window. Pass a file to open its parent folder. If the folder becomes unavailable during launch, the terminal reports the failure and stops before running a command.
- **Renaming tabs.** Choose **Window > Rename Tab…** to set a name that stays put as you switch panes or the shell updates its title. Clear the name to return to automatic naming. The tab tooltip shows the active pane’s local folder when available.
- **Reopening windows.** Quitting saves your open windows, tab order and names, each pane’s folder, and which window, tabs, and panes were selected. It also preserves each window’s size and position and each split’s direction and proportions. On launch, Moon Rabbit opens fresh shells, fits windows to the available displays, and uses your home folder for any unavailable folder. Close the last window to start with a single tab next time.
- **Output and running commands.** Each pane keeps up to 20,000 lines of past output, even after the shell exits. Moon Rabbit asks before closing or quitting when it detects a foreground command, a program that replaced the login shell, a suspended job, or a tool waiting for you. If the job changes while you decide or while an export finishes, Moon Rabbit asks again.
- **File paths.** Drop a file from Finder into a shell pane to paste its path.
- **Terminal bells.** A bell from an inactive pane marks its tab until you view that pane. An unread bell also requests Dock attention once when Moon Rabbit is in the background.
- **Themes.** Choose a theme from **View > Theme**. Moon Rabbit remembers your choice and follows your Mac’s light or dark appearance. The title and tab bars keep the theme background even when a program changes the terminal colors.
- **Terminal font.** Choose a monospace font installed on your Mac from **View > Terminal Font**. Moon Rabbit remembers the family across launches and keeps each pane’s text size when you change it.
- **Secure Keyboard Entry.** Choose **Moon Rabbit > Secure Keyboard Entry** to protect keystrokes from system event monitors while a terminal pane has keyboard focus. A dash in the menu means protection is suspended or a change is pending. The setting starts off each time you launch Moon Rabbit.

<details>
<summary>Keyboard, clipboard, and shell details</summary>

- **Option keys.** Right Option types symbols and accents from your Mac keyboard layout. Left Option sends Meta shortcuts to terminal programs. Press **⌘⌥O** to toggle Option as Meta for text keys in the active pane. Either Option key works with Left Arrow, Right Arrow, or Delete for word editing.
- **Find options.** Use the find field’s menu to match case, match whole words, or search with a regular expression.
- **Clipboard.** Moon Rabbit asks before sending text it flags as unsafe. If a program asks to read the current clipboard contents, choose **Allow Once**. Programs can copy to the clipboard from the focused pane in the active window.
- **Relative file links.** When the local shell hasn't reported its directory, Command-click a detected relative path to review the full path before opening it.
- **Voice input.** If a local program supports voice input, start listening with its own shortcut and allow microphone access when macOS asks. Manage access in **System Settings > Privacy & Security > Microphone**.
- **Find earlier commands.** If your shell marks prompts and output (OSC 133), choose **Previous Prompt** or **Next Prompt** from **View**. The same menu can select the last command’s output for copying or jump to the last failed command still in scrollback.
- **Shell history integration.** Moon Rabbit loads prompt markers in the zsh login shells it starts. Fish 4 or later supplies its own markers. In Bash, run the bundled hook in a Moon Rabbit session or add the command to your Bash login profile after configuring your prompt. Bash 4.4 and later support command output selection and failed-command history. The Bash included with macOS supports prompt navigation.

  ```bash
  source "/Applications/Moon Rabbit.app/Contents/Resources/ShellIntegration/history.bash"
  ```

- **Login shell.** Moon Rabbit opens the login shell set for your Mac account and falls back to `/bin/zsh` if that shell is unavailable. It sets `SHELL` to the path it launches so programs can find your login shell.
- **Needs Input badges.** The badge clears when a local foreground job exits and the shell takes over. When the shell is already in control, or the job is running through SSH or tmux, the badge depends on an update from the tool or shell.

</details>

## Run locally

To build from source, install the full version of Xcode and Git.

```sh
git clone https://github.com/jtlopezdev/moon-rabbit.git
cd moon-rabbit
make tools
open MoonRabbit.xcodeproj
```

In Xcode, select the **MoonRabbit** scheme and press **⌘R** to build and open the app.

## Feedback

[Report a bug or suggest an improvement](https://github.com/jtlopezdev/moon-rabbit/issues/new/choose). For a security vulnerability, see the [security policy](SECURITY.md).

## Development checks

Install Python 3.10 or later to run the full development check.

```sh
make tools
make check
```

Run `make check` before submitting a change. GitHub requires the same check before merging into `main`. First-party executable-line coverage must reach 95% overall, 90% per source file, and 100% for every file in `Sources/Policy/`.

For quality gates, the smoke test, and performance diagnostics, see the [development guide](docs/development.md). For preview builds and publishing, see the [release guide](docs/releases.md).

## License

Copyright (c) 2026 James Lopez. Moon Rabbit is licensed under the GNU General Public License, version 3 or any later version (`GPL-3.0-or-later`). See [LICENSE](LICENSE). This applies to the original Moon Rabbit code, tests, build scripts, SwiftTerm fork contributions, and project assets.

Moon Rabbit includes [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) and [Sparkle](https://sparkle-project.org/) under the MIT license. The download includes their licenses and [third-party notices](LICENSES/). On the GitHub release page, download **Source code and dependencies (.zip)** for the source matching the DMG. Preview ZIPs include their `Source` folder directly. To build from it, copy `Source` to a writable folder and start with `make tools` in [Run locally](#run-locally).
