# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Verify that Xcode records every selected test."""

import argparse
import json
from pathlib import Path
import subprocess
import sys

from partition_tests import SCENARIO_ROWS


# Dedicated smoke commands require a recorded pass with their local fixtures.
CODEX_SMOKE_TEST = "MoonRabbitTests/TerminalWindowTests/realCodexQuestionLifecycleInZsh()"
CODEX_PROJECT_TEST = "MoonRabbitTests/TerminalWindowTests/realCodexProjectWorkflowInLoginZsh()"
CLAUDE_SMOKE_TEST = "MoonRabbitTests/TerminalWindowTests/realClaudeQuestionLifecycleInZsh()"
OPENCODE_SMOKE_TEST = "MoonRabbitTests/TerminalWindowTests/realOpenCodeQuestionLifecycleInZsh()"
AGENT_SMOKE_TESTS = frozenset({
    CODEX_SMOKE_TEST, CODEX_PROJECT_TEST, CLAUDE_SMOKE_TEST, OPENCODE_SMOKE_TEST,
})


def test_cases(nodes, bundle=None):
    for node in nodes:
        kind = node["nodeType"]
        if kind == "Test Case":
            yield f"{bundle}/{node['nodeIdentifier']}", node
        else:
            target = node["name"] if kind in {"Unit test bundle", "UI test bundle"} else bundle
            yield from test_cases(node.get("children", []), target)


def test_outcomes(nodes, bundle=None):
    for test, node in test_cases(nodes, bundle):
        yield test, node["result"], node.get("durationInSeconds")


def read_report(result_bundle):
    info = result_bundle / "Info.plist"
    if not info.is_file() or info.stat().st_size == 0:
        raise ValueError(f"Missing or empty test record {info}")
    result = subprocess.check_output(
        ["xcrun", "xcresulttool", "get", "test-results", "tests", "--path", result_bundle],
        text=True,
    )
    return json.loads(result)


def verify_batch(expected, report, *, allow_agent_smoke_skips=False):
    pending = set(expected)
    issues = []
    for test, node in test_cases(report["testNodes"]):
        outcome = node["result"]
        if test not in pending:
            issues.append(f"{test}: unexpected or duplicate test result")
            continue
        pending.remove(test)
        if allow_agent_smoke_skips and test in AGENT_SMOKE_TESTS and outcome == "Skipped":
            continue
        if outcome != "Passed":
            issues.append(f"{test}: {outcome}")
        if test in SCENARIO_ROWS:
            rows = [child for child in node.get("children", []) if child["nodeType"] == "Arguments"]
            passed = {row["name"] for row in rows if row["result"] == "Passed"}
            count = SCENARIO_ROWS[test]
            if len(rows) != count or len(passed) != count:
                issues.append(f"{test}: expected {count} distinct passing cases, got {len(passed)} of {len(rows)}")
    return issues + [f"{test}: missing from the test result" for test in sorted(pending)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("selection", type=Path)
    parser.add_argument("result_bundle", type=Path)
    parser.add_argument("--timings", action="store_true")
    parser.add_argument("--allow-agent-smoke-skips", action="store_true")
    args = parser.parse_args()
    try:
        expected = args.selection.read_text(encoding="utf-8").splitlines()
        if not expected:
            raise ValueError(f"No tests selected in {args.selection}")
        report = read_report(args.result_bundle)
        issues = verify_batch(expected, report, allow_agent_smoke_skips=args.allow_agent_smoke_skips)
        if args.timings:
            for test, _, seconds in test_outcomes(report["testNodes"]):
                if seconds is not None:
                    print(f"{seconds:6.1f}s  {test}")
    except (KeyError, OSError, TypeError, ValueError, subprocess.CalledProcessError) as error:
        issues = [f"Invalid test results: {error}"]
    for issue in issues:
        print(f"error: {issue}", file=sys.stderr)
    return int(bool(issues))


if __name__ == "__main__":
    sys.exit(main())
