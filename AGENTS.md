# Design principles for Moon Rabbit

## Product decisions

- Build Moon Rabbit as a fast terminal for macOS that works well with minimal configuration. Prefer a macOS convention or a well-chosen default. Before adding a preference, identify the user need that a single default leaves unmet.
- For work in `Packages/MoonPrism/`, read its [package guidance](Packages/MoonPrism/AGENTS.md). Moon Prism owns terminal semantics, screen state, reflow, scrollback and proposed replies. Keep it free of platform and I/O dependencies.
- Moon Rabbit owns the presented snapshot, input destination, consent and write limits. AppKit handles native events, rendering, focus, windows, tabs and menus. The native macOS PTY owns the local process and byte transport.

## Architecture decisions

- Keep policy stateless. Express decisions in `Sources/Policy/` as pure Swift functions over immutable values. Read the clock, environment, preferences, filesystem, and platform state at the boundary. Pass those values in and apply the resulting decision at the boundary that owns the effect.
- Give each function or type one responsibility you can name. Prefer plain functions, structs, and enums. Introduce an abstraction when it captures a coherent operation or isolates an effect.
- Give mutable state one owner and a lifetime. A window controller manages panes and focus. Each pane owns its session. Derive “Needs Input” from each pane’s visible attention episodes and aggregate across all panes in the window. Keep mutable app state out of globals and singletons.
- Snapshot callbacks under their storage lock. Document locks held during delivery and APIs that reacquire them. Release retired receivers outside every lock their deinitializers can reenter. In `PrismOutput`, a capture can call `stop()` and reacquire the reader lock.
- Make state synchronization and cleanup idempotent. Receiving the same blocked status twice should leave one badge, and closing a session twice should terminate its child only once. Preserve every distinct input event, including consecutive identical keystrokes.
- Keep UI mutations on the main actor. Use compiler-checked Swift 6 isolation and cooperative cancellation. Tie observers and tasks to the lifetime of the resource they serve.

## Code Review Rules

- Flag live Find or Copy changes that apply a range to a different source or disagree on which cells produced the text. Validate the source and range together. A deliberately kept reading has its own source.
- Flag delayed input that can reach a replacement pane or job. Recheck the intended destination and permission at dispatch. A saved reading or an unchanged PID alone cannot authorize a write.
- Distinguish a proposed effect, writer admission, submission, transport completion and child receipt. Flag claims of receipt based only on an earlier step. Verify receipt with a controlled child.

## Quality decisions

- Keep the user's desktop free. Run `make tools` once, then `make check` before submission. Use focused CLI checks and the hidden `make test-hosted-accessibility` suite for local work. Leave visible Debug and Release tests, startup probes, agent smokes, UI audits and benchmarks to CI. A request to test or finish work does not grant permission to use the desktop.
- For new AppKit tests, start with AppKit Testing Library, hidden windows, local events and private pasteboards. Use the hosted suite or [register reviewed hidden methods](scripts/hosted_accessibility.py) from the mixed window suite. Reserve foreground fixtures for behavior that depends on actual presentation or system routing.
- If a change needs real keyboard, pointer, focus or accessibility evidence that the hidden host cannot supply, use `make desktop-plan` to identify matching tests. Only with explicit permission for that desktop interaction, run `make test-desktop TEST=method` for the one necessary method. Never expand an empty selection into a suite. Leave unmapped work to CI. Do not set `MOON_RABBIT_ALLOW_DESKTOP`, run Xcode tests directly or launch the app unless the user specifically asks for that interactive run.
- Prefer compiler or lint checks for rules the tools can enforce reliably. Every enabled lint finding and every build warning is a blocker. Apply the same Swift lint rules to production and test code. Fix findings at their source. File-wide suppressions, baselines, warning suppressions, and threshold changes to land a feature are prohibited. A single-line lint exception requires a demonstrated false positive, an inline reason, and explicit review.
- Treat accessibility failures as Quality blockers. Enforce rules through source checks when they can be decided from code. Use native integration tests for keyboard operation, accessible names and focus, status feedback, and rendered contrast. Use the [accessibility checks](docs/development.md#accessibility-checks) to identify which evidence a change needs.
- Review the control flow of the whole operation. Splitting branches across helpers can lower a function’s cyclomatic complexity score while making its behavior harder to follow.
- Test each meaningful policy outcome deterministically, including failures and boundary inputs. When changing session behavior, use a controlled child process to verify the affected launch, input, resize, exit, or cleanup behavior.
- Check for unexpected side effects before later events or cleanup can hide them. For stack-growth regressions, measure stack depth across repeated deliveries. For compiler-sensitive regressions, exercise the normal entry point in an optimized Release build with the pinned CI toolchain.
- For changes to native controls, exercise the user action through the native control and verify the resulting visible or accessible UI in an integration test.
- For UI state driven by asynchronous events, define when each event takes effect and which owner applies it. Use controlled fixtures to verify relevant event orders, including late delivery and the state after pending work has completed.
- When investigating performance, reproduce the problem in a real workflow and compare optimized Release builds on the same workload.

The [README](README.md#development-checks) gives the required checks and coverage thresholds.

## Shipping a change

When the user says “ship it” for the current change, follow the [pull request workflow](docs/development.md#ship-it-with-codex) through a verified squash merge into `main`. A request to open a PR stops short of merging. Signing and publishing a release each require explicit authorization.
