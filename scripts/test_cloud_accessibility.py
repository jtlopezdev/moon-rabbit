# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest

from git_fixture import git_fixture_environment
from test_partition_accessibility import enumeration, identifiers
from test_test_results import report


SCRIPTS = Path(__file__).resolve().parents[1] / "ci_scripts"
REVISION = "a" * 40
FIRST, SECOND = identifiers(2)


class CloudHost(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        # Model Apple's test host. Resolve links at staging time and leave the checkout behind.
        staged = shutil.copytree(SCRIPTS, self.root / "ci_scripts")
        self.hook = staged / "ci_post_xcodebuild.sh"
        self.products = self.root / "Test Products.xctestproducts"
        app = self.products / "Binaries/0/Accessibility/Moon Rabbit Accessibility.app"
        self.stamp = app / "Contents/Resources/MoonRabbitBuildRevision.txt"
        self.stamp.parent.mkdir(parents=True)
        self.stamp.write_text(REVISION + "\n")
        self.bundle = self.root / "result bundle.xcresult"
        self.bundle.mkdir()
        (self.bundle / "Info.plist").write_text("info")
        self.scratch = self.root / "temporary files"
        self.scratch.mkdir()
        tool = self.root / "xcodebuild"
        tool.write_text("""#!/bin/bash
set -eu
[[ $1 == test-without-building && $2 == -testProductsPath && $3 == "$CI_TEST_PRODUCTS_PATH" ]]
[[ " $* " == *" -destination platform=macOS,arch=arm64,variant=macOS "* ]]
[[ " $* " == *" -enumerate-tests -test-enumeration-style flat -test-enumeration-format json "* ]]
[[ " $* " != *" -only-testing"* && " $* " != *" -skip-testing"* ]]
[[ "${@: -2:1}" == -test-enumeration-output-path ]]
printf '%s' "$DISCOVERY" > "${!#}"
echo "${DIAGNOSTIC:-}" >&2
exit "${DISCOVERY_STATUS:-0}"
""")
        tool.chmod(0o755)
        tool = self.root / "xcrun"
        tool.write_text("""#!/bin/bash
set -eu
[[ "$*" == "xcresulttool get test-results tests --path $CI_RESULT_BUNDLE_PATH" ]]
printf '%s' "$REPORT"
""")
        tool.chmod(0o755)

    def check(self, *outcomes, **changes):
        actual = report(*outcomes, bundle="MoonRabbitUITests", kind="UI test bundle")
        environment = dict(PATH=f"{self.root}:{os.environ['PATH']}",
                           CI_XCODE_SCHEME="MoonRabbitAccessibility", CI_XCODEBUILD_ACTION="test-without-building",
                           CI_COMMIT=REVISION, CI_TEST_PRODUCTS_PATH=str(self.products),
                           CI_RESULT_BUNDLE_PATH=str(self.bundle),
                           DISCOVERY=json.dumps(enumeration([SECOND, FIRST])), TMPDIR=str(self.scratch),
                           REPORT=json.dumps(actual))
        result = subprocess.run([self.hook], cwd=self.root, env=environment | changes,
                                capture_output=True, text=True, timeout=10)
        self.assertEqual(list(self.scratch.iterdir()), [])
        return result


class CloudAccessibilityTests(CloudHost):
    def test_no_source_checkout_and_different_result_order(self):
        result = self.check((FIRST, "Passed"), (SECOND, "Passed"))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(REVISION, result.stdout)
        script = SCRIPTS.parent / "scripts/partition_accessibility.py"
        (self.root / "tests.json").write_text(json.dumps(enumeration([SECOND, FIRST])))
        discovered = subprocess.run([sys.executable, "-B", script, self.root],
                                    check=True, text=True, capture_output=True, timeout=10)
        digest = discovered.stderr.split("SHA-256 ")[1].strip()
        self.assertEqual(len(digest), 64)
        self.assertEqual(result.stderr.count(f"2 tests, SHA-256 {digest}"), 2)
        for tests in ([(FIRST, "Passed")], [(FIRST, "Passed"), (identifiers(3)[2], "Passed")]):
            recorded = self.check(*tests)
            self.assertIn("Accessibility recorded:", recorded.stderr)
            self.assertNotEqual(recorded.returncode, 0)
            self.assertIn("missing from the test result", recorded.stderr)

    def test_discovery_must_succeed_and_include_every_test(self):
        disabled = enumeration([FIRST, SECOND])
        disabled["values"][0]["disabledTests"] = [{"identifier": "disabled"}]
        for changes in ({"DISCOVERY_STATUS": "1"}, {"DISCOVERY": "invalid"},
                        {"DIAGNOSTIC": "xcodebuild: WARNING: multiple destinations"},
                        {"DISCOVERY": json.dumps(disabled)}, {"DISCOVERY": json.dumps(enumeration([]))},
                        {"DISCOVERY": json.dumps(enumeration([FIRST, FIRST]))},
                        {"DISCOVERY": json.dumps(enumeration([FIRST, "MoonRabbitUITests//bad()"]))}):
            with self.subTest(changes=changes):
                self.assertNotEqual(self.check((FIRST, "Passed"), (SECOND, "Passed"), **changes).returncode, 0)

    def test_checks_a_changing_inventory_and_extra_results(self):
        third = identifiers(3)[2]
        tests = [(FIRST, "Passed"), (SECOND, "Passed"), (third, "Passed")]
        self.assertNotEqual(self.check(*tests).returncode, 0)
        result = self.check(*tests, DISCOVERY=json.dumps(enumeration(identifiers(3))))
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_build_stage_and_other_schemes_have_no_test_inputs(self):
        self.stamp.unlink()
        for changes in ({"CI_XCODEBUILD_ACTION": "build-for-testing"}, {"CI_XCODE_SCHEME": "MoonRabbitCompatibility"}):
            with self.subTest(changes=changes):
                self.assertEqual(self.check(**changes).returncode, 0)

    def test_requires_matching_revision_and_result_bundle(self):
        for changes in ({"CI_COMMIT": ""}, {"CI_COMMIT": "b" * 40},
                        {"CI_TEST_PRODUCTS_PATH": ""}, {"CI_RESULT_BUNDLE_PATH": ""}):
            with self.subTest(changes=changes):
                self.assertNotEqual(self.check((FIRST, "Passed"), (SECOND, "Passed"), **changes).returncode, 0)
        self.stamp.write_text(REVISION + "-dirty\n")
        self.assertNotEqual(self.check((FIRST, "Passed"), (SECOND, "Passed")).returncode, 0)
        self.stamp.unlink()
        self.assertNotEqual(self.check((FIRST, "Passed"), (SECOND, "Passed")).returncode, 0)

    def test_empty_skipped_failed_or_repeated_results_fail(self):
        self.assertNotEqual(self.check().returncode, 0)
        self.assertNotEqual(self.check(("MoonRabbitUITests//invalid()", "Passed")).returncode, 0)
        for extra in ([(SECOND, "Skipped")], [(SECOND, "Failed")], [(SECOND, "Passed"), (FIRST, "Passed")]):
            with self.subTest(extra=extra):
                self.assertNotEqual(self.check((FIRST, "Passed"), *extra).returncode, 0)


class CloudPullRequestTests(CloudHost):
    def setUp(self):
        super().setUp()
        self.repo = self.root / "Source"
        scripts = self.repo / "scripts"
        scripts.mkdir(parents=True)
        shutil.copytree(SCRIPTS, self.repo / "ci_scripts")
        for name in ("stamp-build-revision", "swiftterm-integrity"):
            shutil.copyfile(SCRIPTS.parent / "scripts" / name, scripts / name)
        (scripts / "prepare-swiftterm").write_text("mkdir -p .build\n")
        (self.repo / ".gitignore").write_text("/.build/\n")
        self.env = git_fixture_environment() | dict(CI_PRIMARY_REPOSITORY_PATH=str(self.repo),
                                                   CI_XCODE_SCHEME="MoonRabbitAccessibility",
                                                   CONFIGURATION="Accessibility")
        self.git("init", "-q", "--template=")
        self.git("add", ".")
        self.git("commit", "-qm", "Target")
        self.base = self.git("rev-parse", "HEAD")
        self.git("commit", "--allow-empty", "-qm", "Source")
        self.source = self.git("rev-parse", "HEAD")
        self.pr = dict(CI_COMMIT=self.source, CI_PULL_REQUEST_NUMBER="42", CI_BUILD_ID="build-1",
                       CI_PULL_REQUEST_SOURCE_COMMIT=self.source, CI_PULL_REQUEST_TARGET_COMMIT=self.base)

    def git(self, *args):
        return subprocess.check_output(
            ["git", "-c", "user.name=Fixture", "-c", "user.email=test@example.org", *args],
            cwd=self.repo, env=self.env, text=True, timeout=10).strip()

    def prepare(self, **changes):
        return subprocess.run([self.repo / "ci_scripts/ci_post_clone.sh"], env=self.env | self.pr | changes,
                              cwd=self.repo, capture_output=True, text=True, timeout=10)

    def build(self):
        checkout = self.prepare()
        self.assertEqual(checkout.returncode, 0, checkout.stderr)
        subprocess.run(["bash", self.repo / "scripts/stamp-build-revision", self.stamp],
                       cwd=self.repo, check=True, env=self.env, timeout=10)

    def verify(self, **changes):
        return self.check((FIRST, "Passed"), (SECOND, "Passed"), **(self.pr | changes))

    def test_merge_requires_the_exact_parents_and_build(self):
        self.git("checkout", "-q", "--detach", self.base)
        self.git("commit", "--allow-empty", "-qm", "New target")
        target = self.git("rev-parse", "HEAD")
        self.git("merge", "-q", "--no-edit", self.source)
        merge = self.git("rev-parse", "HEAD")
        self.assertNotEqual(self.prepare().returncode, 0)
        self.pr["CI_PULL_REQUEST_TARGET_COMMIT"] = target
        self.build()
        self.assertEqual(self.stamp.read_text().strip(), merge)
        result = self.verify()
        self.assertEqual(result.returncode, 0, result.stderr)
        for changes in ({"CI_BUILD_ID": "build-2"}, {"CI_PULL_REQUEST_NUMBER": "43"},
                        {"CI_PULL_REQUEST_TARGET_COMMIT": self.base}, {"CI_COMMIT": merge}):
            with self.subTest(changes=changes):
                self.assertNotEqual(self.verify(**changes).returncode, 0)
        self.stamp.write_text(self.source + "\n")
        self.assertNotEqual(self.verify().returncode, 0)
        self.git("checkout", "-q", "--detach", self.source)
        self.assertNotEqual(self.prepare().returncode, 0)

    def test_fast_forward_requires_ancestry_and_clean_app(self):
        self.assertNotEqual(self.prepare(CI_COMMIT=self.base).returncode, 0)
        self.assertNotEqual(self.prepare(CI_PULL_REQUEST_SOURCE_COMMIT="").returncode, 0)
        self.build()
        self.assertEqual(self.verify().returncode, 0)
        self.assertNotEqual(self.check((FIRST, "Passed"), (SECOND, "Passed"),
                                       CI_COMMIT=self.source).returncode, 0)
        self.stamp.with_name("MoonRabbitCloudPR.txt").unlink()
        self.assertNotEqual(self.verify().returncode, 0)
        (self.repo / "dirty").touch()
        self.build()
        self.assertNotEqual(self.verify().returncode, 0)
