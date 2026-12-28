# <img src="docs/images/moon-rabbit-icon.png" alt="" width="48" height="48"> Moon Rabbit

[![Latest Moon Rabbit release](https://img.shields.io/github/v/release/jtlopezdev/moon-rabbit)](https://github.com/jtlopezdev/moon-rabbit/releases/latest)
[![Quality checks on main](https://github.com/jtlopezdev/moon-rabbit/actions/workflows/quality.yml/badge.svg?branch=main&event=push)](https://github.com/jtlopezdev/moon-rabbit/actions/workflows/quality.yml?query=branch%3Amain+event%3Apush)
[![Accessibility tested in CI](https://img.shields.io/badge/Accessibility-CI%20tested-6554C0)](docs/development.md#accessibility-checks)
[![Builds Powered by GetMac](https://getmac.io/badge.svg)](https://getmac.io)

Moon Rabbit is a native macOS terminal that opens your usual shell. Give each project a tab, run tests alongside a Git diff, and come back to the same layout and folders the next time you open the app.

When a test fails, [ask about the lines you select](#ask-about-terminal-output). If a reply cites those lines, you can jump back to the failure even after the next run passes.

**[Download Moon Rabbit](https://github.com/jtlopezdev/moon-rabbit/releases/latest)** for Apple silicon · macOS 15 Sequoia or later

<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/images/moon-rabbit-terminal-light.png">
  <img src="docs/images/moon-rabbit-terminal.png" alt="Trail Notes in a split terminal. Three lines of a failed distance test are selected on the left. On the right, a draft asks why the distance is 1,000 times too large. The other tabs show a question bubble and an envelope.">
</picture>

*Trail Notes is a sample project. The screenshots show a simulated agent in the right pane.*

## Get started

1. Under **Assets** on the [release page](https://github.com/jtlopezdev/moon-rabbit/releases/latest), download **Moon Rabbit for Apple silicon (.dmg)**. Open it and drag **Moon Rabbit.app** to **Applications**.
2. Launch Moon Rabbit and drop a project folder onto its Dock icon. You can also run `open -a "Moon Rabbit" .` from a shell in that folder.
3. Press **⌘D** to open a second shell beside the first. New panes and tabs start in the active shell’s folder when available.

Quit with **⌘Q** to keep your windows, named tabs, and splits for next time. Moon Rabbit starts fresh shells in those folders. Running commands and past output don’t carry over.

## Find your way around

| Action | Shortcut |
| --- | --- |
| Open a tab or window | ⌘T or ⌘N |
| Split right or below | ⌘D or ⌘⇧D |
| Focus the other pane | ⌘⇧O |
| Search all panes by name, folder, or status | ⌘⇧P |
| Find text in the current pane | ⌘F |
| Scroll through earlier output | Trackpad, mouse wheel, ⇧Page Up or ⇧Page Down |
| Open a web link | ⌘-click |
| Close the active pane or tab | ⌘W |

Try **⌘⇧P** and type part of a folder name. Press Return to switch to that pane. Right-click a tab and choose **Rename Tab…** to give it a name that stays put as you change folders.

Choose a theme and a monospace font from **View**. All five themes follow your Mac’s light or dark appearance. The [user guide](docs/using-moon-rabbit.md) covers more shortcuts, shell integration, file drops, and saving terminal output.

## Work with coding agents

Start a coding agent in one pane and work in another. Moon Rabbit shows the status a program reports in the tab or window title. The [integration tests](docs/development.md#agent-smoke-tests) cover Codex, Claude Code, and OpenCode. Each tool decides which updates to send.

- The **Needs Input** question bubble means a program is waiting for you. Press **⌘⇧U** to jump to the next waiting pane, even in another window. The Dock badge counts waiting panes.
- The **Result Ready** envelope means a program reported finishing a task. Switching tabs leaves the badge in place.

For alerts while you’re in another app, choose **Moon Rabbit > Enable Desktop Notifications…**. Click an alert to return to its pane. [More about badges and notifications](docs/using-moon-rabbit.md#badges-and-notifications)

### Ask about terminal output

1. **Select the lines you want to share.** Click **Ask** beside the crescent in the title bar or press **⌘⇧A**. Moon Rabbit opens a local draft without sending anything.
2. **Review the contents.** Add a question if you like. Expand **Exact prompt** to see the instructions, numbered lines and reference that go with it.
3. **Choose how to share.** Use **Copy for Agent** (⌘Return) and paste into any app. To paste directly into a split, open **Choose Pane** and select the pane running the agent. The screenshot shows **Right pane** already selected.

For direct insertion, click **Review Draft**, check the destination, then click **Insert Draft**. Moon Rabbit queues a paste without pressing Return. **Last paste** shows what it queued. Check the text in the agent before submitting it yourself. [See the draft controls and shortcuts](docs/using-moon-rabbit.md#copy-or-insert-the-draft)

### Check a reply against the original lines

The Trail Notes test expected 2.4 km and got 2400 km. The next run passed. The agent’s reply cites `MR093C4339:2-3` from the failed run. **⌘-click** a reference in your terminal to compare the reply with the saved lines. You can also [select the reference](docs/using-moon-rabbit.md#follow-a-reference-back-to-the-original-output) and click **Show lines 2–3** where **Ask** appeared. Press Escape to return to the terminal.

<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/images/moon-rabbit-check-light.png">
  <img src="docs/images/moon-rabbit-check.png" alt="The rerun passes on the left. Below the reply on the right, Moon Rabbit highlights the two cited lines from the earlier failure, showing 2.4 km expected and 2400 km received.">
</picture>

Keep the draft open to use its references. These work whenever a reply includes the reference from the prompt. Choosing a destination pane doesn’t grant access to the agent’s conversation history.

To inspect commands run by Codex, start in an unsplit tab and choose **Window > Pair with Codex…**. Review the folder and permissions before opening the new session. [How command checks work](docs/using-moon-rabbit.md#check-a-command-codex-ran)

## Run locally

[Moon Prism](Packages/MoonPrism/) is the terminal engine in every build. It interprets output, encodes terminal keys and replies, maintains scrollback, and reflows text on resize. AppKit handles native events and displays the cells. [Moon Rabbit’s macOS PTY](Sources/PTY/) starts the shell and carries the bytes. Only comparison tests link the pinned [SwiftTerm fork](https://github.com/jtlopezdev/SwiftTerm/tree/moon-rabbit).

The engine builds and tests independently on macOS and Linux. See [live sessions and compatibility](docs/development.md#live-moon-prism-sessions) for the supported behavior.

Install Git and the full version of Xcode, then run the following commands.

```sh
git clone https://github.com/jtlopezdev/moon-rabbit.git
cd moon-rabbit
make tools
open MoonRabbit.xcodeproj
```

Select the **MoonRabbit** scheme and press **⌘R**. To build the Release app from the command line, run `make build`. It prints the path to [Moon Rabbit.app](docs/development.md#run-moon-rabbit).

## Development checks

With Python 3.10 or later installed, run `make tools` and `make check` before submitting a change. The local check keeps your desktop free. It runs tooling, source, policy and Moon Prism checks and compiles app test targets when their inputs change. Use `make test-hosted-accessibility` to exercise AppKit controls and terminal input in hidden windows. `make desktop-plan` lists relevant foreground audits without running them.

GitHub Quality runs the full native suites and enforces coverage. Moon Rabbit and Moon Prism must each reach 95% executable-line coverage overall and 90% per source file. Every file in `Sources/Policy/` must reach 100%. Run `make test-moon-prism` to check just the isolated engine.

See the [development guide](docs/development.md) for tests and accessibility checks, the [agent walkthrough](docs/development.md#share-a-selection-with-an-agent) for testing Ask, and the [release guide](docs/releases.md) for packaging and publishing.

[Report a bug or suggest an improvement](https://github.com/jtlopezdev/moon-rabbit/issues/new/choose) · [Report a security vulnerability privately](SECURITY.md)

## License

Copyright (c) 2026 James Lopez. The original Moon Rabbit code, tests, build scripts, SwiftTerm fork contributions, and project assets are licensed under the [GNU General Public License, version 3 or later](LICENSE) (`GPL-3.0-or-later`).

The separate [Moon Prism package](Packages/MoonPrism/README.md#origin-and-license) uses [MPL-2.0](Packages/MoonPrism/LICENSE). Its marked Swift example uses [MIT-0](Packages/MoonPrism/LICENSES/MIT-0.txt). Contributions follow the license of the component they change.

Combined builds of Moon Rabbit are GPL-3.0-or-later. Under [MPL §3.3](https://www.mozilla.org/en-US/MPL/2.0/#responsibilities), we also make the incorporated Moon Prism source available under GPL-3.0-or-later while preserving its MPL-2.0 terms and notices. [Source archives and licenses](docs/releases.md#moon-prism-in-source-archives)

Moon Rabbit includes [Sparkle](https://sparkle-project.org/). The source archive also includes [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) for tests. Both upstream projects use the MIT license. Downloads include their licenses and [third-party notices](LICENSES/).

For the source matching a DMG, download **Source code and dependencies (.zip)** from the same release. Preview ZIPs include a `Source` folder. Copy `Source` to a writable location, open it in your terminal, and follow [Run locally](#run-locally) starting at `make tools`.
