# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Split Xcode's discovered tests across fresh AppKit test hosts."""

import argparse
import json
from pathlib import Path
import sys

from optimized_tests import DEBUG_FAMILIES, HIDDEN_ONLY, OPTIMIZED


# This suite can open more than 100 native windows in a single test host.
TESTS_PER_HOST = 48


# Xcode discovers a method once, even when it launches many separate fixtures.
# The same inventory budgets each family and checks its recorded argument results.
def scenario_rows(methods):
    counts = {}
    seen = set()
    for test in methods:
        if test.identifier in seen:
            raise ValueError(f"Duplicate test registration: {test.identifier}")
        seen.add(test.identifier)
        if test.rows is not None:
            counts[test.identifier] = test.rows
    return counts


SCENARIO_ROWS = scenario_rows((*DEBUG_FAMILIES, *HIDDEN_ONLY, *OPTIMIZED))


def fixture_slots(identifier):
    rows = SCENARIO_ROWS.get(identifier)
    if "/TerminalWindowTests/" not in identifier:
        return rows or 1
    if rows:
        # One fixture per row plus the window method's animation allowance.
        return rows + 1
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


def partition_tests(enumeration, *, required=()):
    identifiers = discovered_tests(enumeration)
    if missing := set(required).difference(identifiers):
        raise ValueError(f"Missing scenario families: {sorted(missing)}")
    return host_batches(identifiers)


def selected_tests(text):
    return host_batches(checked_tests(text.splitlines()))


def host_batches(identifiers):
    batches = []
    remaining = 0
    for identifier in identifiers:
        slots = fixture_slots(identifier)
        if slots > TESTS_PER_HOST:
            raise ValueError(f"{identifier} needs {slots} slots in a host limited to {TESTS_PER_HOST}.")
        if remaining < slots:
            batches.append([])
            remaining = TESTS_PER_HOST
        batches[-1].append(identifier)
        remaining -= slots
    return batches


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--selection", action="store_true", help="Read a list of optimized test identifiers")
    mode.add_argument("--optimized", action="store_true", help="Write the reviewed Release selection to the first path")
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    arguments = parser.parse_args()
    try:
        if arguments.optimized:
            names = checked_tests([test.identifier for test in OPTIMIZED])
            with arguments.source.open("x", encoding="utf-8") as selection:
                selection.write("\n".join(names) + "\n")
            batches = host_batches(names)
        else:
            text = arguments.source.read_text(encoding="utf-8")
            batches = selected_tests(text) if arguments.selection else partition_tests(
                json.loads(text), required=SCENARIO_ROWS
            )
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
