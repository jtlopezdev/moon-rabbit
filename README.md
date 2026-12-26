# <img src="docs/images/moon-rabbit-icon.png" alt="" width="48" height="48"> Moon Rabbit

[![Latest Moon Rabbit release](https://img.shields.io/github/v/release/jtlopezdev/moon-rabbit)](https://github.com/jtlopezdev/moon-rabbit/releases/latest)
[![Quality checks on main](https://github.com/jtlopezdev/moon-rabbit/actions/workflows/quality.yml/badge.svg?branch=main&event=push)](https://github.com/jtlopezdev/moon-rabbit/actions/workflows/quality.yml?query=branch%3Amain+event%3Apush)
[![Accessibility tested in CI](https://img.shields.io/badge/Accessibility-CI%20tested-6554C0)](docs/development.md#accessibility-checks)
[![Builds Powered by GetMac](https://getmac.io/badge.svg)](https://getmac.io)

Moon Rabbit is a native macOS terminal that opens your usual shell. Give each project a tab, run tests alongside a Git diff, and come back to the same layout and folders the next time you open the app.

If a coding agent needs an answer while you’re working elsewhere, press **⌘⇧U** to jump straight to the question, even in another window.

**[Download Moon Rabbit](https://github.com/jtlopezdev/moon-rabbit/releases/latest)** for Apple silicon · macOS 15 Sequoia or later

<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/images/moon-rabbit-terminal-light.png">
  <img src="docs/images/moon-rabbit-terminal.png" alt="Moon Rabbit showing Git history and test results side by side. The Documentation tab has a Result Ready envelope and Code review has a Needs Input question bubble.">
</picture>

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

Start your agent in one pane and keep working in another. Moon Rabbit shows the status your agent reports on its tab or in the window title. The [integration tests](docs/development.md#agent-smoke-tests) cover Codex, Claude Code, and OpenCode. Each tool decides which updates to send.

- **Needs Input** means a program is waiting for you. The Dock badge counts waiting panes. Press **⌘⇧U** to focus the next one.
- **Result Ready** means a program reported that it finished a task. Switching tabs leaves the badge in place so you can come back to it.

For alerts while you’re in another app, choose **Moon Rabbit > Enable Desktop Notifications…**. Click an alert to return to its pane. [More about badges and notifications](docs/using-moon-rabbit.md#badges-and-notifications)

## Run locally

[Moon Prism](Packages/MoonPrism/) is the terminal engine in every build. It interprets the session, maintains the screen and scrollback, and reflows text on resize. AppKit displays the cells and handles input. The pinned [SwiftTerm fork](https://github.com/jtlopezdev/SwiftTerm/tree/moon-rabbit) still starts the local shell and supplies the PTY.

The engine builds and tests independently on macOS and Linux. See [live sessions and compatibility](docs/development.md#live-moon-prism-sessions) for the supported behavior. [Experimental Moon Rabbit](docs/development.md#experimental-moon-rabbit) adds searchable retained readings, [shared selections for agents](docs/development.md#share-a-selection-with-an-agent) and optional activity tracking. The regular app has no recorder.

Install Git and the full version of Xcode, then run the following commands.

```sh
git clone https://github.com/jtlopezdev/moon-rabbit.git
cd moon-rabbit
make tools
open MoonRabbit.xcodeproj
```

Select the **MoonRabbit** scheme and press **⌘R**.

To try the separate developer build, run `make experimental` and open the **Experimental Moon Rabbit.app** it prints. [Using the two apps together](docs/development.md#experimental-moon-rabbit)

In Experimental, select a few lines and click **Ask** (⇧⌘A). Add a question if useful. Open **Exact prompt** to see what will leave. **Copy for Agent** works with any app. In a split, **Choose Pane** lets you select a running CLI. **Review Draft** checks the destination. **Insert Draft** queues a paste without Return. **Last paste** reopens exactly what was queued. Check the CLI before submitting it yourself.

When a reply cites a saved line, select the reference and click **Show line 2** or ⌘-click the reference. You can check the original lines even after a rerun. **Escape** returns to the invoking pane. [Walkthrough](docs/development.md#share-a-selection-with-an-agent) · [Design decisions](docs/shared-context.md)

## Development checks

With Python 3.10 or later installed, run `make tools` and `make check` before submitting a change. Moon Rabbit and Moon Prism must each reach 95% executable-line coverage overall and 90% per source file. Every file in `Sources/Policy/` must reach 100%. Run `make test-moon-prism` to check just the isolated engine.

See the [development guide](docs/development.md) for tests and accessibility checks, and the [release guide](docs/releases.md) for packaging and publishing.

[Report a bug or suggest an improvement](https://github.com/jtlopezdev/moon-rabbit/issues/new/choose) · [Report a security vulnerability privately](SECURITY.md)

## License

Copyright (c) 2026 James Lopez. The original Moon Rabbit code, tests, build scripts, SwiftTerm fork contributions, and project assets are licensed under the [GNU General Public License, version 3 or later](LICENSE) (`GPL-3.0-or-later`).

The separate [Moon Prism package](Packages/MoonPrism/README.md#origin-and-license) uses [MPL-2.0](Packages/MoonPrism/LICENSE). Its marked Swift example uses [MIT-0](Packages/MoonPrism/LICENSES/MIT-0.txt). Contributions follow the license of the component they change.

Combined builds of Moon Rabbit are GPL-3.0-or-later. Under [MPL §3.3](https://www.mozilla.org/en-US/MPL/2.0/#responsibilities), we also make the incorporated Moon Prism source available under GPL-3.0-or-later while preserving its MPL-2.0 terms and notices. [Source archives and licenses](docs/releases.md#moon-prism-in-source-archives)

Moon Rabbit includes [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) and [Sparkle](https://sparkle-project.org/) under the MIT license. Downloads include their licenses and [third-party notices](LICENSES/).

For the source matching a DMG, download **Source code and dependencies (.zip)** from the same release. Preview ZIPs include a `Source` folder. Copy `Source` to a writable location, open it in your terminal, and follow [Run locally](#run-locally) starting at `make tools`.
