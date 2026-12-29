# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Compare Xcode's independent UI test enumeration with the recorded test identities."""

import hashlib
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

from partition_tests import discovered_tests


def inventory(identifiers, source):
    # GitHub reserves stdout for the matrix. Hash names independently of order and sharding.
    selection = ("\n".join(sorted(identifiers)) + "\n").encode("utf-8")
    print(f"Accessibility {source}: {len(identifiers)} tests, SHA-256 {hashlib.sha256(selection).hexdigest()}",
          file=sys.stderr)
    return selection


def accessibility_tests(enumeration):
    tests = discovered_tests(enumeration)
    if enumeration["values"][0]["disabledTests"] != []:
        raise ValueError("Accessibility tests must all be enabled.")
    for test in tests:
        parts = test.split("/")
        if len(parts) != 3 or parts[0] != "MoonRabbitUITests" or not all(parts) or test.splitlines() != [test]:
            raise ValueError(f"Invalid UI test identifier: {test}")
    return tests


def discover_products(root, derived_data):
    # Only the build host has the project. Its scheme selects native macOS
    # unambiguously, unlike a standalone .xctestproducts destination.
    with TemporaryDirectory(prefix="moon-rabbit-discovery-") as directory:
        output = Path(directory) / "tests.json"
        result = subprocess.run([
            "xcodebuild", "test-without-building", "-project", "MoonRabbit.xcodeproj",
            "-scheme", "MoonRabbitAccessibility", "-disableAutomaticPackageResolution",
            "-destination", "platform=macOS,arch=arm64", "-derivedDataPath", derived_data,
            "-enumerate-tests", "-test-enumeration-style", "flat", "-test-enumeration-format", "json",
            "-test-enumeration-output-path", output,
        ], cwd=root, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=120)
        print(result.stdout, file=sys.stderr)
        result.check_returncode()
        if "warning:" in result.stdout.lower():
            raise ValueError("Xcode reported a warning during UI test discovery.")
        enumeration = json.loads(output.read_text(encoding="utf-8"))
        inventory(accessibility_tests(enumeration), "discovered")
        return enumeration


def report_cloud_results(bundle, enumeration):
    from check_test_results import read_report, test_outcomes, verify_batch

    expected = accessibility_tests(enumeration)
    report = read_report(bundle)
    recorded = [test for test, _, _ in test_outcomes(report["testNodes"])]
    inventory(recorded, "recorded")
    failures = verify_batch(expected, report)
    for failure in failures:
        print(f"error: {failure}", file=sys.stderr)
    return int(bool(failures))
