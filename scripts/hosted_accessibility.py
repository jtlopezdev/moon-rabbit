# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Run only reviewed, hidden AppKit tests and check every result."""

import argparse
import json
import os
from pathlib import Path
import platform
import plistlib
import subprocess
from tempfile import TemporaryDirectory
from uuid import NAMESPACE_URL, uuid5

from check_test_results import read_report, test_cases, verify_batch
from optimized_tests import HIDDEN_ONLY, OPTIMIZED
from partition_tests import SCENARIO_ROWS, checked_tests, discovered_tests, host_batches


HOSTED_SUITE = "MoonRabbitTests/TerminalHostedAccessibilityTests"
# Discovery lists a parameterized method once. Each ordering needs its own result.
EXPORT_CASES = {
    f"{HOSTED_SUITE}/hostedExportCancellationLeavesTheOtherRevisionAlone(cancel:)": ("0", "1"),
    f"{HOSTED_SUITE}/hostedExportFailureKeepsItsWindowAndRevision(failureFirst:)": ("false", "true"),
    f"{HOSTED_SUITE}/hostedExportKeepsEachWindowsSnapshot(reverseWrites:)": ("false", "true"),
    f"{HOSTED_SUITE}/hostedExportToSameFileKeepsLastAcceptanceAfterPaneClose()": (),
    f"{HOSTED_SUITE}/hostedExportTwoFailuresKeepSeparateRetrySnapshots()": (),
    f"{HOSTED_SUITE}/hostedExportWritesHistoryWithUnmodifiedCompletions(sameFile:)": ("false", "true"),
}
# Both lists opt into the hidden host explicitly in optimized_tests.py.
HIDDEN_WINDOW_TESTS = tuple(sorted(test.name for test in (*HIDDEN_ONLY, *OPTIMIZED) if test.hidden))
WINDOW_METHODS = ["MoonRabbitTests/TerminalWindowTests/" + name for name in HIDDEN_WINDOW_TESTS]
# The pure replay suite shares the app's exit-status policy. Keep its local
# coverage alongside the corresponding hidden menu and keyboard actions.
COMMAND_METHODS = [test.identifier for test in OPTIMIZED if test.suite == "TerminalCompletedCommandTests"]


def selected_tests(enumeration):
    discovered = discovered_tests(enumeration)
    hosted = [name for name in discovered if name.startswith(HOSTED_SUITE + "/")]
    families = {name for name in SCENARIO_ROWS if name.startswith(HOSTED_SUITE + "/")}
    missing = families.union(WINDOW_METHODS, COMMAND_METHODS, EXPORT_CASES).difference(discovered)
    if missing:
        raise ValueError(f"Missing hidden tests {sorted(missing)}")
    return checked_tests(hosted + WINDOW_METHODS + COMMAND_METHODS)


def require_agent(info, identifier):
    if info.get("CFBundleIdentifier") != identifier or info.get("LSBackgroundOnly") is not True:
        raise ValueError("Expected the isolated background-only Moon Rabbit test host.")


def require_test_host(products, identifier):
    # LSBackgroundOnly alone doesn't suppress the app delegate's normal startup.
    specs = list(products.glob("MoonRabbit_*.xctestrun"))
    if len(specs) != 1:
        raise ValueError("Expected one Moon Rabbit test run in the hosted build.")
    spec = plistlib.loads(specs[0].read_bytes())
    if set(spec) - {"__xctestrun_metadata__"} != {"MoonRabbitTests"}:
        raise ValueError("Expected only MoonRabbitTests in the hosted build.")
    target = spec["MoonRabbitTests"]
    if (
        target.get("TestHostBundleIdentifier") != identifier
        or target.get("TestHostPath") != "__TESTROOT__/Debug/Moon Rabbit.app"
        or target.get("TestBundlePath") != "__TESTHOST__/Contents/PlugIns/MoonRabbitTests.xctest"
        or target.get("EnvironmentVariables", {}).get("MOON_RABBIT_TEST_HOST") != "1"
        or os.environ.get("TEST_RUNNER_MOON_RABBIT_TEST_HOST", "1") != "1"
    ):
        raise ValueError("Expected the isolated Debug host with MOON_RABBIT_TEST_HOST=1.")


def verify_results(batch, report):
    issues = verify_batch(batch, report)
    for test, node in test_cases(report["testNodes"]):
        if test not in EXPORT_CASES:
            continue
        cases = sorted(
            (child["name"], child["result"])
            for child in node.get("children", []) if child["nodeType"] == "Arguments"
        )
        expected = [(name, "Passed") for name in EXPORT_CASES[test]]
        if cases != expected:
            issues.append(f"{test}: expected {expected}, recorded {cases}")
    if issues:
        raise ValueError("\n".join(issues))


def run(directory, derived=Path(".build/HostedAccessibility")):
    # Give each checkout its own agent, separate from the running Debug app.
    identifier = "local.moonrabbit.hosted-" + uuid5(NAMESPACE_URL, Path.cwd().as_uri()).hex
    build = [
        "xcodebuild", "-project", "MoonRabbit.xcodeproj", "-scheme", "MoonRabbit",
        "-configuration", "Debug", "-destination", f"platform=macOS,arch={platform.machine()}",
        "-parallel-testing-enabled", "NO", "-derivedDataPath", derived,
        "-clonedSourcePackagesDirPath", ".build/SourcePackages", "-disableAutomaticPackageResolution",
        "-enableCodeCoverage", "NO", "ONLY_ACTIVE_ARCH=YES", "CODE_SIGN_IDENTITY=-",
        "CODE_SIGN_STYLE=Manual", "INFOPLIST_KEY_LSBackgroundOnly=YES",
        f"MOON_RABBIT_DEBUG_BUNDLE_ID={identifier}",
    ]
    subprocess.run([*build, "build-for-testing"], check=True)
    products = derived / "Build/Products"
    info = products / "Debug/Moon Rabbit.app/Contents/Info.plist"
    require_agent(plistlib.loads(info.read_bytes()), identifier)
    require_test_host(products, identifier)
    # Keep the same scheme for native macOS. A standalone run spec also matches
    # Catalyst and DriverKit on this host.
    return run_batches(build, directory)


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
    batches = host_batches(tests)
    # Without an -only-testing filter Xcode can launch the entire foreground suite.
    if any(not batch for batch in batches) or [name for batch in batches for name in batch] != tests:
        raise ValueError("Invalid hidden test batch plan.")
    for index, batch in enumerate(batches):
        result = directory / f"tests-{index}.xcresult"
        filters = [f"-only-testing:{name}" for name in batch]
        subprocess.run(
            [*build, *filters, "-resultBundlePath", result, "test-without-building"], check=True
        )
        verify_results(batch, read_report(result))
    return len(tests)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--validate-discovery", type=Path, help="Check a CI test list without launching Xcode")
    listing = parser.parse_args().validate_discovery
    if listing:
        selected_tests(json.loads(listing.read_text(encoding="utf-8")))
    else:
        with TemporaryDirectory(prefix="hosted-", dir=".build") as scratch:
            count = run(Path(scratch))
        print(f"Verified {count} hidden test methods.")
