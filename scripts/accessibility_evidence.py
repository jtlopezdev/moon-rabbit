# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Compare the complete GitHub discovery with recorded Apple test identities."""

import hashlib
from pathlib import Path
import subprocess
import sys


def inventory(identifiers, source):
    # GitHub reserves stdout for the matrix. Hash names independently of order and sharding.
    selection = ("\n".join(sorted(identifiers)) + "\n").encode("utf-8")
    print(f"Accessibility {source}: {len(identifiers)} tests, SHA-256 {hashlib.sha256(selection).hexdigest()}",
          file=sys.stderr)
    return selection


def report_cloud_results(bundle):
    from check_test_results import read_report, test_outcomes

    # Only GitHub has the independent discovery. A green Apple check alone cannot prove completeness.
    identifiers = set()
    failures = []
    for test, outcome, _ in test_outcomes(read_report(bundle)["testNodes"]):
        parts = test.split("/")
        if len(parts) != 3 or parts[0] != "MoonRabbitUITests" or not all(parts) or test.splitlines() != [test]:
            raise ValueError(f"Invalid UI test identifier: {test}")
        if test in identifiers:
            raise ValueError(f"Duplicate test result: {test}")
        identifiers.add(test)
        if outcome != "Passed":
            failures.append(f"{test}: {outcome}")
    if not identifiers:
        raise ValueError("No recorded accessibility tests.")
    inventory(identifiers, "recorded")
    for failure in failures:
        print(f"error: {failure}", file=sys.stderr)
    return int(bool(failures))


if __name__ == "__main__":
    try:
        sys.exit(report_cloud_results(Path(sys.argv[1])))
    except (KeyError, OSError, TypeError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"error: Invalid accessibility evidence: {error}")
