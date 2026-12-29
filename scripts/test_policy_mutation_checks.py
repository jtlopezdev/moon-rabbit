# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest

from check_policy_mutations import verify
from git_fixture import commit_file, git, git_fixture_environment


SCRIPTS = Path(__file__).resolve().parent
VERSION = "1.7.1"


def baseline(status="survived"):
    return {"undetected": [
        {"file": "Sources/Policy/Fixture.swift", "line": 13, "fingerprint": "exempt", "status": status},
    ]}


def report(**outcomes):
    return {
        "schemaVersion": "1",
        "config": {"toolVersion": VERSION},
        "files": {
            "Fixture.swift": {
                "mutants": [
                    {"fingerprint": fingerprint, "status": status}
                    for fingerprint, status in outcomes.items()
                ],
            },
        },
    }


class MutationResultVerificationTests(unittest.TestCase):
    def test_only_an_unchanged_exemption_passes_without_review(self):
        for recorded, before, after in (
            ("survived", "Survived", "NoCoverage"), ("noCoverage", "NoCoverage", "Survived"),
        ):
            with self.subTest(recorded=recorded):
                expected = baseline(recorded)
                self.assertEqual(verify(report(exempt=before), expected, VERSION), [])
                changed = report(exempt=after)
                issues = verify(changed, expected, VERSION)
                self.assertEqual(len(issues), 1)
                self.assertIn(f"changed verdict from {before} to {after}", issues[0])
                # One fingerprint can appear with both undetected verdicts.
                changed["files"]["Fixture.swift"]["mutants"].append({"fingerprint": "exempt", "status": before})
                issues = verify(changed, expected, VERSION)
                self.assertEqual(len(issues), 1)
                self.assertIn(f"changed verdict from {before} to NoCoverage, Survived", issues[0])

    def test_requires_removal_of_a_caught_or_missing_exemption(self):
        for results in (report(exempt="Killed"), report(another="Killed")):
            with self.subTest(results=results):
                issues = verify(results, baseline(), VERSION)
                self.assertEqual(len(issues), 1)
                self.assertIn("Sources/Policy/Fixture.swift:13", issues[0])
                self.assertIn("no longer undetected", issues[0])

    def test_refuses_an_empty_result_or_an_unscored_result(self):
        for results in (report(), report(exempt="CompileError")):
            with self.subTest(results=results), self.assertRaisesRegex(ValueError, "no scored mutants"):
                verify(results, baseline(), VERSION)

    def test_refuses_wrong_tool_version_and_missing_report(self):
        with self.assertRaisesRegex(ValueError, "tool version"):
            verify(report(exempt="Survived"), baseline(), "0.0.0")
        with TemporaryDirectory() as temporary:
            missing = Path(temporary) / "report.json"
            result = subprocess.run(
                ["python3", "-B", SCRIPTS / "check_policy_mutations.py", missing, missing, VERSION],
                capture_output=True, text=True, check=False,
            )
            self.assertEqual(result.returncode, 1)
            self.assertIn("Invalid mutation results", result.stderr)


class MutationSelectionTests(unittest.TestCase):
    def setUp(self):
        temporary = TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        git(self.root, "init", "-q", "--template=")
        git(self.root, "commit", "--allow-empty", "-qm", "Base")

    def selection(self):
        return subprocess.run(
            ["bash", SCRIPTS / "select-policy-mutations"], cwd=self.root, env=git_fixture_environment(),
            capture_output=True, text=True, check=False,
        )

    def test_only_policy_and_gate_changes_select_mutations(self):
        for path, expected in (
            ("Sources/Policy/Fixture.swift", "true"),
            ("Sources/TerminalWindow.swift", "false"),
            ("Tests/Policy/Fixture.swift", "true"),
            ("docs/development.md", "false"),
            ("Package.swift", "true"),
            ("Makefile", "true"),
            ("Config/PolicyMutationBaseline.json", "true"),
            ("scripts/select-policy-mutations", "true"),
            ("scripts/test-policy-mutations", "true"),
            ("scripts/check", "false"),
            ("scripts/check_policy_mutations.py", "true"),
            (".github/workflows/policy-mutation.yml", "true"),
            (".github/workflows/quality.yml", "true"),
        ):
            with self.subTest(path=path):
                commit_file(self.root, path)
                result = self.selection()
                self.assertEqual((result.returncode, result.stdout), (0, f"mutation={expected}\n"))

    def test_selects_a_test_moved_out_of_policy(self):
        commit_file(self.root, "Tests/Policy/Moving.swift")
        git(self.root, "mv", "Tests/Policy/Moving.swift", "Tests/Moving.swift")
        git(self.root, "commit", "-qm", "Move")
        result = self.selection()
        self.assertEqual((result.returncode, result.stdout), (0, "mutation=true\n"))

    def test_selects_an_earlier_policy_edit_in_a_multi_commit_pr(self):
        git(self.root, "branch", "base")
        git(self.root, "checkout", "-qb", "change")
        commit_file(self.root, "Tests/Policy/Fixture.swift")
        commit_file(self.root, "docs/development.md")
        git(self.root, "checkout", "-q", "base")
        git(self.root, "merge", "-q", "--no-ff", "change")
        result = self.selection()
        self.assertEqual((result.returncode, result.stdout), (0, "mutation=true\n"))

    def test_propagates_a_git_failure_without_a_skip_result(self):
        result = self.selection()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(result.stdout, "")
