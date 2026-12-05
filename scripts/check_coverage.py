# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Apply first-party line coverage requirements to an xccov JSON report."""

from dataclasses import dataclass
import json
import os
from pathlib import Path
import sys


APP_PRODUCT = "Moon Rabbit.app"
OVERALL_MINIMUM = 95
FILE_MINIMUM = 90
POLICY_MINIMUM = 100


@dataclass(frozen=True)
class LineCounts:
    covered: int
    executable: int

    @classmethod
    def from_report(cls, entry):
        covered = entry["coveredLines"]
        executable = entry["executableLines"]
        if type(covered) is not int or type(executable) is not int:
            raise ValueError("Coverage counts must be integers.")
        if not 0 <= covered <= executable:
            raise ValueError("Covered lines must be between zero and executable lines.")
        return cls(covered, executable)

    def below(self, percent):
        return self.covered * 100 < self.executable * percent

    def describe(self):
        if self.executable == 0:
            return "0 executable lines"
        percent = self.covered * 100 / self.executable
        return f"{percent:.2f}% ({self.covered}/{self.executable} lines)"


def evaluate(report, source_files, root):
    """Return totals and diagnostics without reading files or changing state."""
    targets = [target for target in report["targets"] if target["name"] == APP_PRODUCT]
    if len(targets) != 1:
        raise ValueError(f"Expected exactly one {APP_PRODUCT} target in coverage.")

    coverage = {}
    for entry in targets[0]["files"]:
        path = Path(entry["path"])
        if not path.is_absolute():
            raise ValueError(f"Expected an absolute source path in coverage: {path}")
        if not path.is_relative_to(root):
            continue
        relative = path.relative_to(root)
        if relative not in source_files:
            continue
        if relative in coverage:
            raise ValueError(f"Duplicate coverage entry: {relative}")
        coverage[relative] = LineCounts.from_report(entry)

    issues = [f"{path}: missing from coverage" for path in sorted(source_files - coverage.keys())]
    for path, counts in sorted(coverage.items()):
        minimum = POLICY_MINIMUM if path.is_relative_to("Sources/Policy") else FILE_MINIMUM
        if counts.below(minimum):
            issues.append(f"{path}: {counts.describe()}, requires {minimum}%")

    totals = LineCounts(
        sum(counts.covered for counts in coverage.values()),
        sum(counts.executable for counts in coverage.values()),
    )
    if totals.executable == 0:
        issues.append("No executable lines were reported for first-party source.")
    elif totals.below(OVERALL_MINIMUM):
        issues.append(f"Overall: {totals.describe()}, requires {OVERALL_MINIMUM}%")
    return totals, issues


def main():
    if len(sys.argv) != 3:
        print("usage: check_coverage.py xccov.json git-swift-files", file=sys.stderr)
        return 2

    root = Path(__file__).resolve().parents[1]
    try:
        report = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
        paths = map(os.fsdecode, Path(sys.argv[2]).read_bytes().split(b"\0"))
        source_files = {
            Path(path) for path in paths
            if path.startswith("Sources/") and (root / path).is_file()
        }
        totals, issues = evaluate(report, source_files, root)
    except (KeyError, OSError, TypeError, ValueError) as error:
        print(f"error: invalid coverage input: {error}", file=sys.stderr)
        return 1

    for issue in issues:
        print(f"error: {issue}", file=sys.stderr)
    if not issues:
        print(f"First-party line coverage passed at {totals.describe()}.")
    return int(bool(issues))


if __name__ == "__main__":
    sys.exit(main())
