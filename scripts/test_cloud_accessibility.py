# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import json
import os
from pathlib import Path
import shutil
import sys

from git_fixture import git, git_fixture_environment
from script_fixture import ScriptCase, NONZERO, fixture, stub_tool
from xcode_fixture import identifiers, report, ui_enumeration as enumeration


SCRIPTS = Path(__file__).resolve().parents[1] / "ci_scripts"
FIRST, SECOND = identifiers(2)


class CloudHost(ScriptCase):
    def setUp(self):
        self.root = self.temporary()
        # Model Apple's test host. Resolve links at staging time and leave the checkout behind.
        staged = shutil.copytree(SCRIPTS, self.root / "ci_scripts")
        self.hook = staged / "ci_post_xcodebuild.sh"
        self.products = self.root / "Test Products.xctestproducts"
        app = self.products / "Binaries/0/Accessibility/Moon Rabbit Accessibility.app"
        self.stamp = app / "Contents/Resources/MoonRabbitBuildRevision.txt"
        self.manifest = self.products / "MoonRabbitAccessibility.json"
        self.repo = self.root / "Source"
        self.repo.mkdir()
        self.env = git_fixture_environment() | dict(
            PATH=f"{self.root}:{os.environ['PATH']}", CI_BUILD_ID="build-1",
            CI_XCODE_SCHEME="MoonRabbitAccessibility", CI_TEST_PRODUCTS_PATH=str(self.products))
        self.git("init", "-q", "--template=")
        self.git("commit", "--allow-empty", "-qm", "Target")
        self.base = self.git("rev-parse", "HEAD")
        self.env["CI_COMMIT"] = self.base
        fixture(self.stamp, self.base + "\n")
        self.bundle = self.root / "result bundle.xcresult"
        fixture(self.bundle / "Info.plist", "info")
        self.scratch = self.root / "temporary files"
        self.scratch.mkdir()
        stub_tool(self.root / "xcodebuild", """set -eu
[[ $1 == test-without-building && $2 == -project && $3 == MoonRabbit.xcodeproj ]]
[[ $4 == -scheme && $5 == MoonRabbitAccessibility ]]
[[ " $* " == *" -destination platform=macOS,arch=arm64 -derivedDataPath $CI_DERIVED_DATA_PATH "* ]]
[[ " $* " == *" -enumerate-tests -test-enumeration-style flat -test-enumeration-format json "* ]]
[[ " $* " != *" -only-testing"* && " $* " != *" -skip-testing"* ]]
[[ "${@: -2:1}" == -test-enumeration-output-path ]]
printf '%s' "$DISCOVERY" > "${!#}"
echo "${DIAGNOSTIC:-}" >&2
exit "${DISCOVERY_STATUS:-0}"
""")
        stub_tool(self.root / "xcrun", """set -eu
[[ "$*" == "xcresulttool get test-results tests --path $CI_RESULT_BUNDLE_PATH" ]]
printf '%s' "$REPORT"
""")

    def git(self, *args):
        return git(self.repo, *args).strip()

    def hook_result(self, status=0, **changes):
        result = self.command(self.hook, cwd=self.root, env=self.env | changes, status=status)
        self.assertEqual(list(self.scratch.iterdir()), [])
        return result

    def discover(self, **changes):
        params = dict(CI_XCODEBUILD_ACTION="build-for-testing", CI_PRIMARY_REPOSITORY_PATH=str(self.repo),
                      CI_DERIVED_DATA_PATH=str(self.root / "Derived Data"), TMPDIR=str(self.scratch),
                      DISCOVERY=json.dumps(enumeration([SECOND, FIRST])))
        return self.hook_result(**(params | changes))

    def check(self, *outcomes, **changes):
        actual = report(*outcomes, bundle="MoonRabbitUITests", kind="UI test bundle")
        params = dict(CI_XCODEBUILD_ACTION="test-without-building", CI_RESULT_BUNDLE_PATH=str(self.bundle),
                      REPORT=json.dumps(actual))
        return self.hook_result(**(params | changes))


class CloudAccessibilityTests(CloudHost):
    def test_no_source_checkout_and_different_result_order(self):
        discovery = self.discover().stderr
        self.repo.rename(self.root / "Unavailable")
        result = self.check((FIRST, "Passed"), (SECOND, "Passed"))
        self.assertIn(self.base, result.stdout)
        script = SCRIPTS.parent / "scripts/partition_accessibility.py"
        (self.root / "tests.json").write_text(json.dumps(enumeration([SECOND, FIRST])))
        discovered = self.command(sys.executable, "-B", script, self.root)
        digest = discovered.stderr.split("SHA-256 ")[1].strip()
        self.assertEqual(len(digest), 64)
        self.assertIn(f"2 tests, SHA-256 {digest}", discovery)
        self.assertIn(f"2 tests, SHA-256 {digest}", result.stderr)
        for tests in ([(FIRST, "Passed")], [(FIRST, "Passed"), (identifiers(3)[2], "Passed")]):
            recorded = self.check(*tests, status=NONZERO)
            self.assertIn("Accessibility recorded:", recorded.stderr)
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
                self.discover(status=NONZERO, **changes)
                self.assertFalse(self.manifest.exists())

    def test_checks_a_changing_inventory_and_extra_results(self):
        third = identifiers(3)[2]
        tests = [(FIRST, "Passed"), (SECOND, "Passed"), (third, "Passed")]
        self.discover()
        self.check(*tests, status=NONZERO)
        self.manifest.unlink()
        self.discover(DISCOVERY=json.dumps(enumeration(identifiers(3))))
        self.check(*tests)

    def test_other_schemes_and_non_test_actions_have_no_test_inputs(self):
        self.stamp.unlink()
        for changes in ({"CI_XCODEBUILD_ACTION": "archive"}, {"CI_XCODE_SCHEME": "MoonRabbitCompatibility"}):
            with self.subTest(changes=changes):
                self.check(**changes)

    def test_requires_matching_revision_and_result_bundle(self):
        self.check((FIRST, "Passed"), (SECOND, "Passed"), status=NONZERO)
        self.discover()
        for changes in ({"CI_COMMIT": ""}, {"CI_COMMIT": "b" * 40},
                        {"CI_TEST_PRODUCTS_PATH": ""}, {"CI_RESULT_BUNDLE_PATH": ""}):
            with self.subTest(changes=changes):
                self.check((FIRST, "Passed"), (SECOND, "Passed"), status=NONZERO, **changes)
        self.stamp.write_text(self.base + "-dirty\n")
        self.check((FIRST, "Passed"), (SECOND, "Passed"), status=NONZERO)
        self.stamp.unlink()
        self.check((FIRST, "Passed"), (SECOND, "Passed"), status=NONZERO)

    def test_empty_skipped_failed_or_repeated_results_fail(self):
        self.discover()
        self.check(status=NONZERO)
        self.check(("MoonRabbitUITests//invalid()", "Passed"), status=NONZERO)
        for extra in ([(SECOND, "Skipped")], [(SECOND, "Failed")], [(SECOND, "Passed"), (FIRST, "Passed")]):
            with self.subTest(extra=extra):
                self.check((FIRST, "Passed"), *extra, status=NONZERO)


class CloudPullRequestTests(CloudHost):
    def setUp(self):
        super().setUp()
        self.git("commit", "--allow-empty", "-qm", "Source")
        self.source = self.git("rev-parse", "HEAD")
        self.env.update(CI_COMMIT=self.source, CI_PULL_REQUEST_NUMBER="42",
                        CI_PULL_REQUEST_SOURCE_COMMIT=self.source, CI_PULL_REQUEST_TARGET_COMMIT=self.base)
        self.stamp.write_text(self.source + "\n")

    def verify(self, **changes):
        return self.check((FIRST, "Passed"), (SECOND, "Passed"), **changes)

    def test_merge_requires_the_exact_parents_and_build(self):
        self.git("checkout", "-q", "--detach", self.base)
        self.git("commit", "--allow-empty", "-qm", "New target")
        target = self.git("rev-parse", "HEAD")
        self.git("merge", "-q", "--no-edit", self.source)
        merge = self.git("rev-parse", "HEAD")
        self.discover(status=NONZERO)
        self.stamp.write_text(merge + "\n")
        self.discover(status=NONZERO)
        self.env["CI_PULL_REQUEST_TARGET_COMMIT"] = target
        self.discover()
        self.verify()
        for changes in ({"CI_BUILD_ID": "build-2"}, {"CI_PULL_REQUEST_NUMBER": "43"},
                        {"CI_PULL_REQUEST_TARGET_COMMIT": self.base}, {"CI_COMMIT": merge}):
            with self.subTest(changes=changes):
                self.verify(status=NONZERO, **changes)
        self.stamp.write_text(self.source + "\n")
        self.verify(status=NONZERO)
        self.manifest.unlink()
        self.git("checkout", "-q", "--detach", self.source)
        self.discover(status=NONZERO)

    def test_fast_forward_requires_ancestry_and_clean_app(self):
        self.discover(CI_COMMIT=self.base, status=NONZERO)
        self.discover(CI_PULL_REQUEST_SOURCE_COMMIT="", status=NONZERO)
        self.discover()
        self.verify()
        self.stamp.write_text(self.source + "-dirty\n")
        self.verify(status=NONZERO)
        self.stamp.write_text(self.source + "\n")
        self.env = {key: value for key, value in self.env.items() if not key.startswith("CI_PULL_REQUEST_")}
        self.verify(status=NONZERO)
