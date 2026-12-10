# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Verify that a successful mutation run produced results and still needs each exemption."""

import argparse
import json
from pathlib import Path
import sys


UNDETECTED = {"Survived", "NoCoverage"}
SCORED = UNDETECTED | {"Killed", "Timeout"}


def verify(report, baseline, tool_version):
    if report["schemaVersion"] != "1" or report["config"]["toolVersion"] != tool_version:
        raise ValueError("Report schema or tool version does not match the pinned runner")

    outcomes = {}
    for source in report["files"].values():
        for mutant in source["mutants"]:
            outcomes.setdefault(mutant["fingerprint"], set()).add(mutant["status"])
    if not any(statuses & SCORED for statuses in outcomes.values()):
        raise ValueError("Report contains no scored mutants")

    issues = []
    for entry in baseline["undetected"]:
        statuses = outcomes.get(entry["fingerprint"])
        if not statuses or not statuses <= UNDETECTED:
            outcome = ", ".join(sorted(statuses)) if statuses else "absent from the report"
            issues.append(
                f"{entry['file']}:{entry['line']}: baseline entry {entry['fingerprint']} "
                f"is no longer undetected ({outcome}). Resolve the verdict or remove the entry."
            )
    return issues


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("tool_version")
    args = parser.parse_args()
    try:
        report = json.loads(args.report.read_text(encoding="utf-8"))
        baseline = json.loads(args.baseline.read_text(encoding="utf-8"))
        issues = verify(report, baseline, args.tool_version)
    except (AttributeError, KeyError, OSError, TypeError, ValueError) as error:
        issues = [f"Invalid mutation results: {error}"]
    for issue in issues:
        print(f"error: {issue}", file=sys.stderr)
    return int(bool(issues))


if __name__ == "__main__":
    sys.exit(main())
