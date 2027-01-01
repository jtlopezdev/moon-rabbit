<!--
SPDX-FileCopyrightText: 2026 James Lopez
SPDX-License-Identifier: MPL-2.0
-->

# Developing Moon Prism

Keep this Swift package usable on macOS and Linux in a directory of its own. Start with the [supported grammar and ownership rules](README.md). The standard library supplies the engine. Tests use Swift Testing. Keep application types, native UI, I/O and process observation in the host.

- Start with a small synthetic interaction. Identify what the caller can observe, which facts it supplies and an independently derived result that would disprove the proposed rule. Make a failing test exercise the public implementation before changing behavior.
- Pass observations explicitly. Keep decisions over values pure. Each `Screen` has one serial owner for edit identity. A saved board alone cannot resume a stream. Branch from the continuation, including partial input and pending wrap. A rejected chunk must consume no identities.
- Test retained spelling separately from the survival of an original write. Check both the answer and the evidence, including gaps, sibling paths and the first destructive edit. A retained reading gives nobody permission to send input.
- Vary transport partitions while holding action points fixed. Then move an action. Compare ordered edits and proposed replies, including repeats. Inspecting a result twice must be safe. A replay cannot predict how a real process responds to a changed request.
- Keep history optional. Measure optimized workloads before changing storage or adding indirection. Challenge important assertions with a deliberate defect. Use a native host test for claims about routing, accessibility or delivered effects.

## Code Review Rules

- Flag replay paths that reconstruct a live session from visible rows. Branch from the full `LiveSession` so a partial control sequence, incomplete scalar or pending wrap survives.
- Flag `LiveSession.replay` changes that merge, reorder or drop effect groups. Keep one group per observation, including empty groups and repeated replies. A refused input can still have a proposal.

## Verification and licensing

Run `swift build`, `swift test` and `swift test -c release` here. From the Moon Rabbit repository root also run `make test-moon-prism` and follow the repository's review and lint rules. Fix warnings and lint findings at the source. Keep public API additions small and motivated by a consumer.

Use `SPDX-License-Identifier: MPL-2.0` on Swift files, including tests. The marked README integration example uses MIT-0. Check provenance before importing any code. Keep dated experiments in the separate research repository.
