# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Run only reviewed, hidden AppKit tests and check every result."""

import json
from pathlib import Path
import platform
import plistlib
import subprocess
import sys
from tempfile import TemporaryDirectory
from uuid import NAMESPACE_URL, uuid5

from partition_tests import discovered_tests, host_batches


HOSTED_SUITE = "MoonRabbitTests/TerminalHostedAccessibilityTests"
# Other methods in TerminalWindowTests present windows or interact with the desktop.
# Keep these identifiers explicit. A missing test must fail the run.
HIDDEN_WINDOW_TESTS = (
    "findFeedbackKeepsTheQuerySelectedForReplacement()",
    "findKeepsTypedQueriesLiteralWhenFocusLeaves()",
    "hostedPaneReservesTheMinimumFindViewport()",
    "inactiveDirectoryReportSamplesOnlyTheReportingPane()",
    "longPickerLabelsLeaveRoomForSplitPositionAndStatus(width:)",
    "newResultBadgeExposesItsMarkInEveryTheme(_:)",
    "retainedFindReturnsKeyboardFocusToTheDocument()",
    "retainedFindWrapsInBothDirectionsWithoutSharingAQuery()",
    "retainedWrapKeepsTheScrolledRow(hasDistantSelection:)",
    "retainedWrapReflowsOnResize()",
    "retainedWrapShortcutKeepsTheActiveResponder()",
    "retainedWrappingIsLocalAndKeepsFindAndCopy()",
    "tabBadgesRenderTheSameMarksInEveryTheme(_:)",
    "tabMenuRetargetsOneRenameItemWithoutRevealingHiddenWindows()",
)
WINDOW_METHODS = ["MoonRabbitTests/TerminalWindowTests/" + name for name in HIDDEN_WINDOW_TESTS]


def selected_tests(enumeration):
    discovered = discovered_tests(enumeration)
    hosted = [name for name in discovered if name.startswith(HOSTED_SUITE + "/")]
    if not hosted:
        raise ValueError("No hosted accessibility tests discovered.")
    missing = set(WINDOW_METHODS).difference(discovered)
    if missing:
        raise ValueError(f"Missing hidden window tests {sorted(missing)}")
    return hosted + WINDOW_METHODS


def require_agent(info, identifier):
    if info.get("CFBundleIdentifier") != identifier or info.get("LSUIElement") is not True:
        raise ValueError("Expected the isolated Moon Rabbit test agent.")


def run(directory):
    # Give each checkout its own agent, separate from the running Debug app.
    identifier = "local.moonrabbit.hosted-" + uuid5(NAMESPACE_URL, Path.cwd().as_uri()).hex
    derived = Path(".build/HostedAccessibility")
    build = [
        "xcodebuild", "-project", "MoonRabbit.xcodeproj", "-scheme", "MoonRabbit",
        "-configuration", "Debug", "-destination", f"platform=macOS,arch={platform.machine()}",
        "-parallel-testing-enabled", "NO", "-derivedDataPath", derived,
        "-clonedSourcePackagesDirPath", ".build/SourcePackages", "-disableAutomaticPackageResolution",
        "-enableCodeCoverage", "NO", "ONLY_ACTIVE_ARCH=YES", "CODE_SIGN_IDENTITY=-",
        "CODE_SIGN_STYLE=Manual", "INFOPLIST_KEY_LSUIElement=YES",
        f"MOON_RABBIT_DEBUG_BUNDLE_ID={identifier}",
    ]
    subprocess.run([*build, "build-for-testing"], check=True)
    info = derived / "Build/Products/Debug/Moon Rabbit.app/Contents/Info.plist"
    require_agent(plistlib.loads(info.read_bytes()), identifier)
    count = run_batches(build, directory)
    print(f"Verified {count} hidden test methods.")


def run_batches(build, directory):
    # Xcode 27.3 omitted parameterized methods when given their exact identifiers
    # during enumeration. Discover the scheme, then filter every execution.
    listing = directory / "tests.json"
    subprocess.run([
        *build, "-enumerate-tests", "-test-enumeration-style", "flat",
        "-test-enumeration-format", "json", "-test-enumeration-output-path", listing,
        "test-without-building",
    ], check=True)
    tests = selected_tests(json.loads(listing.read_text(encoding="utf-8")))
    for index, batch in enumerate(host_batches(tests)):
        selection = directory / f"selection-{index}"
        selection.write_text("\n".join(batch) + "\n", encoding="utf-8")
        result = directory / f"tests-{index}.xcresult"
        filters = [f"-only-testing:{name}" for name in batch]
        subprocess.run(
            [*build, *filters, "-resultBundlePath", result, "test-without-building"], check=True
        )
        subprocess.run(
            [sys.executable, "-B", "scripts/check_test_results.py", selection, result], check=True
        )
    return len(tests)


if __name__ == "__main__":
    with TemporaryDirectory(prefix="hosted-", dir=".build") as scratch:
        run(Path(scratch))
