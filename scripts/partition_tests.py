# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Split Xcode's discovered tests across fresh AppKit test hosts."""

import argparse
import json
from pathlib import Path
import sys


# This suite can open more than 100 native windows in a single test host.
TESTS_PER_HOST = 48


def fixture_slots(identifier):
    if "/TerminalWindowTests/" not in identifier:
        return 1
    # Window and sheet animations can outlive even a single test. Reserve
    # at least two slots per window method to keep PTY writes serviceable.
    # Xcode enumerates multi-argument matrices of up to ten cases only once.
    return 10 if identifier.count(":") > 1 else 2


def discovered_tests(enumeration):
    values = enumeration["values"]
    if enumeration["errors"] or len(values) != 1:
        raise ValueError("Expected one successful test enumeration.")

    return checked_tests([test["identifier"] for test in values[0]["enabledTests"]])


def checked_tests(identifiers):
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


def selected_tests(text):
    return host_batches(checked_tests(text.splitlines()))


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
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--selection", action="store_true", help="Read a list of optimized test identifiers")
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    arguments = parser.parse_args()
    try:
        text = arguments.source.read_text(encoding="utf-8")
        batches = selected_tests(text) if arguments.selection else partition_tests(json.loads(text))
        destination = arguments.destination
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
