# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Agree on test assignments across independently built UI test suites."""

import json
import math
from pathlib import Path
import sys

from accessibility_evidence import accessibility_tests, inventory
from local_checks import AUDITS


SECONDS = {name: audit.seconds for name, audit in AUDITS.items() if audit.seconds is not None}
DEFAULT_SECONDS = 12
TARGET_SECONDS = 180
MAX_RUNNERS = 4


def estimate(identifier):
    name = identifier.rsplit("/", 1)[-1].removesuffix("()")
    return SECONDS.get(name, DEFAULT_SECONDS)


def plan(enumeration):
    tests = accessibility_tests(enumeration)
    count = min(MAX_RUNNERS, len(tests), math.ceil(sum(map(estimate, tests)) / TARGET_SECONDS))
    groups = [[] for _ in range(count)]
    totals = [0] * count
    for test in sorted(tests, key=lambda name: (-estimate(name), name)):
        index = min(range(count), key=totals.__getitem__)
        groups[index].append(test)
        totals[index] += estimate(test)
    if any(not group for group in groups) or sorted(sum(groups, [])) != sorted(tests):
        raise ValueError("Each accessibility test must have exactly one runner.")
    return groups


def main():
    directory = Path(sys.argv[1])
    enumeration = json.loads((directory / "tests.json").read_text(encoding="utf-8"))
    groups = plan(enumeration)
    indices = list(range(1, len(groups) + 1))
    report = json.dumps({"groups": indices, "assignments": groups}) + "\n"
    (directory / "plan.json").write_text(report, encoding="utf-8")
    if len(sys.argv) > 2 and Path(sys.argv[2]).read_text(encoding="utf-8") != report:
        raise SystemExit("Worker discovered a different accessibility test plan.")
    for index, tests in zip(indices, groups):
        (directory / f"group-{index}").write_text("\n".join(tests) + "\n", encoding="utf-8")
    (directory / "all").write_bytes(inventory(sum(groups, []), "discovered"))
    print(json.dumps(indices))


if __name__ == "__main__":
    main()
