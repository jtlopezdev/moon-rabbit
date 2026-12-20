# Design principles for Moon Rabbit

## Product decisions

- Build Moon Rabbit as a fast terminal for macOS that works well with minimal configuration. Prefer a macOS convention or a well-chosen default. Before adding a preference, identify the user need that a single default leaves unmet.
- Moon Prism owns terminal semantics, screen state, reflow, scrollback and replies for every pane. AppKit owns the native view, rendering, input, focus, windows, tabs and menus. Keep SwiftTerm confined to the local process and PTY boundary. Keep the engine free of platform and I/O dependencies.

## Architecture decisions

- Keep policy stateless. Express decisions in `Sources/Policy/` as pure Swift functions over immutable values. Read the clock, environment, preferences, filesystem, and platform state at the boundary. Pass those values in and apply the resulting decision at the boundary that owns the effect.
- Give each function or type one responsibility you can name. Prefer plain functions, structs, and enums. Introduce an abstraction when it captures a coherent operation or isolates an effect.
- Derive values from their owner when possible. Any app-owned mutable state needs one owner and a lifetime. Each window controller owns its session. Derive “Needs Input” from that session’s current status. Keep mutable app state out of globals and singletons.
- Read lock-protected callbacks through a read-only snapshot. Document which locks remain held during delivery and which APIs would reacquire them. When replacing a terminal host receiver, keep the retired receiver alive until both the storage and terminal locks are released, since its deinitializer can call back into the terminal.
- Make state synchronization and cleanup idempotent. Receiving the same blocked status twice should leave one badge, and closing a session twice should terminate its child only once. Preserve every distinct input event, including consecutive identical keystrokes.
- Keep UI mutations on the main actor. Use compiler-checked Swift 6 isolation and cooperative cancellation. Tie observers and tasks to the lifetime of the resource they serve.

## Quality decisions

- Prefer compiler or lint checks for rules the tools can enforce reliably. Every enabled lint finding and every build warning is a blocker. Apply the same Swift lint rules to production and test code. Fix findings at their source. File-wide suppressions, baselines, warning suppressions, and threshold changes to land a feature are prohibited. A single-line lint exception requires a demonstrated false positive, an inline reason, and explicit review.
- Treat accessibility failures as Quality blockers. Enforce rules through source checks when they can be decided from code. Use native integration tests for keyboard operation, accessible names and focus, status feedback, and rendered contrast. Use the [accessibility checks](docs/development.md#accessibility-checks) to identify which evidence a change needs.
- Review the control flow of the whole operation. Splitting branches across helpers can lower a function’s cyclomatic complexity score while making its behavior harder to follow.
- Test each meaningful policy outcome deterministically, including failures and boundary inputs. When changing session behavior, use a controlled child process to verify the affected launch, input, resize, exit, or cleanup behavior.
- Check for unexpected side effects before later events or cleanup can hide them. For stack-growth regressions, measure stack depth across repeated deliveries. For compiler-sensitive regressions, exercise the normal entry point in an optimized Release build with the pinned CI toolchain.
- For changes to native controls, exercise the user action through the native control and verify the resulting visible or accessible UI in an integration test.
- For UI state driven by asynchronous events, define when each event takes effect and which owner applies it. Use controlled fixtures to verify relevant event orders, including late delivery and the state after pending work has completed.
- When investigating performance, reproduce the problem in a real workflow and compare optimized Release builds on the same workload.

The [README](README.md#development-checks) gives the required checks and coverage thresholds.
