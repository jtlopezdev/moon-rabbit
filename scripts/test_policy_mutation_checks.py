# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest

from check_policy_mutations import verify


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
    def test_keeps_a_live_exemption(self):
        for recorded, status in (("survived", "Survived"), ("noCoverage", "NoCoverage")):
            with self.subTest(status=status):
                self.assertEqual(verify(report(exempt=status), baseline(recorded), VERSION), [])

    def test_requires_review_when_an_exemption_changes_coverage(self):
        for recorded, before, after in (
            ("survived", "Survived", "NoCoverage"), ("noCoverage", "NoCoverage", "Survived"),
        ):
            with self.subTest(recorded=recorded):
                issues = verify(report(exempt=after), baseline(recorded), VERSION)
                self.assertEqual(len(issues), 1)
                self.assertIn(f"changed verdict from {before} to {after}", issues[0])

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
        self.environment = {
            "PATH": os.environ.get("PATH", os.defpath),
            "GIT_CONFIG_GLOBAL": os.devnull,
            "GIT_CONFIG_NOSYSTEM": "1",
        }
        self.git("init", "-q", "--template=")
        self.git("commit", "--allow-empty", "-qm", "Base")

    def git(self, *args):
        subprocess.run(
            ["git", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.com", *args],
            cwd=self.root, env=self.environment, capture_output=True, check=True,
        )

    def add(self, path):
        file = self.root / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.touch()
        self.git("add", path)
        self.git("commit", "-qm", "Change")

    def selection(self):
        return subprocess.run(
            ["bash", SCRIPTS / "select-policy-mutations"], cwd=self.root, env=self.environment,
            capture_output=True, text=True, check=False,
        )

    def test_selects_policy_sources_tests_and_gate_inputs(self):
        for path in (
            "Sources/Policy/Fixture.swift", "Tests/Policy/Fixture.swift", "Package.swift",
            "Config/PolicyMutationBaseline.json", "scripts/check_policy_mutations.py",
        ):
            with self.subTest(path=path):
                self.add(path)
                result = self.selection()
                self.assertEqual((result.returncode, result.stdout), (0, "mutation=true\n"))

    def test_skips_unrelated_application_and_documentation_changes(self):
        for path in ("Sources/TerminalWindow.swift", "docs/development.md"):
            with self.subTest(path=path):
                self.add(path)
                result = self.selection()
                self.assertEqual((result.returncode, result.stdout), (0, "mutation=false\n"))

    def test_selects_a_test_moved_out_of_policy(self):
        self.add("Tests/Policy/Moving.swift")
        self.git("mv", "Tests/Policy/Moving.swift", "Tests/Moving.swift")
        self.git("commit", "-qm", "Move")
        result = self.selection()
        self.assertEqual((result.returncode, result.stdout), (0, "mutation=true\n"))

    def test_selects_an_earlier_policy_edit_in_a_multi_commit_pr(self):
        self.git("branch", "base")
        self.git("checkout", "-qb", "change")
        self.add("Tests/Policy/Fixture.swift")
        self.add("docs/development.md")
        self.git("checkout", "-q", "base")
        self.git("merge", "-q", "--no-ff", "change")
        result = self.selection()
        self.assertEqual((result.returncode, result.stdout), (0, "mutation=true\n"))

    def test_propagates_a_git_failure_without_a_skip_result(self):
        result = self.selection()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(result.stdout, "")
