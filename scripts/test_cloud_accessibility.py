# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
import unittest

from test_partition_accessibility import enumeration, identifiers
from test_test_results import report


SCRIPTS = Path(__file__).resolve().parents[1] / "ci_scripts"
REVISION = "a" * 40
FIRST, SECOND = identifiers(2)


class CloudAccessibilityTests(unittest.TestCase):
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
        self.tool("xcodebuild", """
[[ $1 == test-without-building && $2 == -testProductsPath && $3 == "$CI_TEST_PRODUCTS_PATH" ]]
[[ " $* " == *" -enumerate-tests "* && ${@:$#-1:1} == -test-enumeration-output-path ]]
printf '%s' "$DISCOVERY" > "${!#}"
""")
        self.tool("xcrun", """
[[ "$*" == "xcresulttool get test-results tests --path $CI_RESULT_BUNDLE_PATH" ]]
printf '%s' "$REPORT"
""")

    def tool(self, name, body):
        path = self.root / name
        path.write_text("#!/bin/bash\nset -eu\n" + body)
        path.chmod(0o755)

    def check(self, *outcomes, **changes):
        actual = report(*outcomes, bundle="MoonRabbitUITests", kind="UI test bundle")
        environment = dict(PATH=f"{self.root}:{os.environ['PATH']}", TMPDIR=str(self.scratch),
                           CI_XCODE_SCHEME="MoonRabbitAccessibility", CI_XCODEBUILD_ACTION="test-without-building",
                           CI_COMMIT=REVISION, CI_TEST_PRODUCTS_PATH=str(self.products),
                           CI_RESULT_BUNDLE_PATH=str(self.bundle), DISCOVERY=json.dumps(enumeration([SECOND, FIRST])),
                           REPORT=json.dumps(actual))
        result = subprocess.run([self.hook], cwd=self.root, env=environment | changes,
                                capture_output=True, text=True, timeout=10)
        self.assertEqual(list(self.scratch.iterdir()), [])
        return result

    def test_no_source_checkout_and_different_result_order(self):
        result = self.check((FIRST, "Passed"), (SECOND, "Passed"))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(REVISION, result.stdout)
        digest = hashlib.sha256(f"{FIRST}\n{SECOND}\n".encode()).hexdigest()
        self.assertIn(f"2 tests, SHA-256 {digest}", result.stderr)

    def test_build_stage_and_other_schemes_have_no_test_inputs(self):
        self.stamp.unlink()
        for changes in ({"CI_XCODEBUILD_ACTION": "build-for-testing"}, {"CI_XCODE_SCHEME": "MoonRabbitCompatibility"}):
            with self.subTest(changes=changes):
                self.assertEqual(self.check(**changes).returncode, 0)

    def test_wrong_product_or_discovery_cannot_certify_a_run(self):
        for changes in ({"CI_COMMIT": ""}, {"CI_COMMIT": "b" * 40}, {"DISCOVERY": json.dumps(enumeration([]))},
                        {"CI_TEST_PRODUCTS_PATH": ""}, {"CI_RESULT_BUNDLE_PATH": ""}):
            with self.subTest(changes=changes):
                self.assertNotEqual(self.check((FIRST, "Passed"), (SECOND, "Passed"), **changes).returncode, 0)
        self.stamp.write_text(REVISION + "-dirty\n")
        self.assertNotEqual(self.check((FIRST, "Passed"), (SECOND, "Passed")).returncode, 0)
        self.stamp.unlink()
        self.assertNotEqual(self.check((FIRST, "Passed"), (SECOND, "Passed")).returncode, 0)

    def test_incomplete_skipped_failed_or_repeated_tests_fail(self):
        for extra in ([], [(SECOND, "Skipped")], [(SECOND, "Failed")], [(SECOND, "Passed"), (FIRST, "Passed")]):
            with self.subTest(extra=extra):
                self.assertNotEqual(self.check((FIRST, "Passed"), *extra).returncode, 0)
