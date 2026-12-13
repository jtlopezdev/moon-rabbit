# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Split Xcode's discovered tests across fresh AppKit test hosts."""

import json
from pathlib import Path
import sys


# This suite can open more than 100 native windows in a single test host.
TESTS_PER_HOST = 48


def fixture_slots(identifier):
    # Xcode enumerates a parameterized method once. Multi-argument window tests
    # currently run up to ten cases, each of which can create windows and sheets.
    if "/TerminalWindowTests/" not in identifier or ":" not in identifier:
        return 1
    return 10 if identifier.count(":") > 1 else 2


def discovered_tests(enumeration):
    values = enumeration["values"]
    if enumeration["errors"] or len(values) != 1:
        raise ValueError("Expected one successful test enumeration.")

    identifiers = [test["identifier"] for test in values[0]["enabledTests"]]
    if not identifiers or any(
        not isinstance(identifier, str) or not identifier or "\n" in identifier
        for identifier in identifiers
    ):
        raise ValueError("Expected nonempty, single-line test identifiers.")
    if len(set(identifiers)) != len(identifiers):
        raise ValueError("The test enumeration contains duplicate identifiers.")
    return identifiers


def partition_tests(enumeration):
    return host_batches(discovered_tests(enumeration))


def host_batches(identifiers):
    batches = [[]]
    remaining = TESTS_PER_HOST
    for identifier in identifiers:
        slots = fixture_slots(identifier)
        if remaining < slots:
            batches.append([])
            remaining = TESTS_PER_HOST
        batches[-1].append(identifier)
        remaining -= slots
    return batches


def main():
    try:
        batches = partition_tests(json.loads(Path(sys.argv[1]).read_text(encoding="utf-8")))
        destination = Path(sys.argv[2])
        destination.mkdir()
        for index, batch in enumerate(batches, start=1):
            (destination / f"Tests-{index:03}").write_text(
                "\n".join(batch) + "\n", encoding="utf-8"
            )
    except (KeyError, OSError, TypeError, ValueError) as error:
        print(f"error: preparing test hosts: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
