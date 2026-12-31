# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Build and test a clean copy of Moon Prism outside the application checkout."""

import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
from xml.etree import ElementTree

from check_coverage import evaluate, match_coverage


def check_manifest(manifest):
    """Inspect the evaluated SwiftPM manifest before any dependency resolution."""
    if manifest["name"] != "MoonPrism" or manifest["dependencies"]:
        raise ValueError("MoonPrism must be a standalone package with no package dependencies.")
    tools_major = int(manifest["toolsVersion"]["_version"].split(".")[0])
    if tools_major < 6 or manifest["swiftLanguageVersions"] not in (None, ["6"]):
        raise ValueError("Use Swift 6 tools and language mode for MoonPrism.")
    products = manifest["products"]
    if (len(products) != 1 or products[0]["name"] != "MoonPrism"
            or "library" not in products[0]["type"] or products[0]["targets"] != ["MoonPrism"]):
        raise ValueError("Expected the MoonPrism library product.")
    targets = {target["name"]: target for target in manifest["targets"]}
    if {name: target["type"] for name, target in targets.items()} != {
        "MoonPrism": "regular", "MoonPrismTests": "test",
    }:
        raise ValueError("Expected only the MoonPrism library and its test target.")
    if targets["MoonPrism"]["dependencies"]:
        raise ValueError("MoonPrism must have no target dependencies.")
    for target in targets.values():
        for setting in target["settings"]:
            if setting["tool"] == "linker" or "unsafeFlags" in setting["kind"]:
                raise ValueError("MoonPrism must have no linker settings or unsafe flags.")
            if "swiftLanguageMode" in setting["kind"]:
                raise ValueError("Inherit Swift language mode from the package in both targets.")


def swift_sources(package, directory):
    return {file.relative_to(package) for file in (package / directory).rglob("*.swift")}


def check_target_sources(package, description):
    """Match SwiftPM's file lists to the directories used for source checks and coverage."""
    targets = {target["name"]: target for target in description["targets"]}
    for name, directory in (("MoonPrism", "Sources"), ("MoonPrismTests", "Tests")):
        target = targets.get(name)
        if target is None:
            raise ValueError(f"SwiftPM did not describe the {name} target.")
        # Target paths are package-relative. Each source path is relative to its target.
        compiled = {Path(target["path"]) / source for source in target["sources"]}
        expected = swift_sources(package, directory)
        if missing := expected - compiled:
            raise ValueError(f"{name} omits {min(missing)}.")
        if extra := compiled - expected:
            raise ValueError(f"{name} includes an unexpected source {min(extra)}.")


def coverage_summary(package, report):
    # SwiftPM exports LLVM coverage, while the application uses xccov.
    sources = swift_sources(package, "Sources")
    entries = (
        {"path": file["filename"], "coveredLines": file["summary"]["lines"]["covered"],
         "executableLines": file["summary"]["lines"]["count"]}
        for data in report["data"] for file in data["files"]
    )
    totals, issues = evaluate(match_coverage(entries, sources, package), sources)
    if issues:
        raise ValueError("\n".join(issues))
    return totals.describe()


def swift(package, *arguments):
    result = subprocess.run(["swift", *arguments], cwd=package, capture_output=True, text=True)
    print(result.stderr, end="", file=sys.stderr)
    if result.returncode or re.search(r"(?im)(?:^|\s)warning:|^LLVM Profile Error:", result.stdout + result.stderr):
        print(result.stdout, end="")
        raise ValueError(f"Failed or emitted warnings: swift {' '.join(arguments)}")
    return result.stdout


def verify_runs(debug, release):
    # SwiftPM can exit successfully with zero tests when a build condition hides a suite.
    def cases(report):
        if any(report.find(f".//{tag}") is not None for tag in ("skipped", "failure", "error")):
            raise ValueError("Every Moon Prism test must run and pass.")
        return sorted((case.attrib["classname"], case.attrib["name"]) for case in report.iter("testcase"))

    expected = cases(debug)
    if not expected or cases(release) != expected:
        raise ValueError("Expected the same nonempty Moon Prism test suite in Debug and Release.")


def check(package):
    check_manifest(json.loads(swift(package, "package", "dump-package")))
    check_target_sources(package, json.loads(swift(package, "package", "describe", "--type", "json")))
    flags = ["-Xswiftc", "-warnings-as-errors"]
    print(swift(package, "build", *flags), end="")
    debug = package.parent / "debug.xml"
    release = package.parent / "release.xml"
    tests = ["test", "--disable-xctest", *flags]
    # Parallel runs of the same binary can disagree on covered lines. Serialize
    # only the instrumented run and keep the Release suite parallel.
    print(swift(package, *tests, "--no-parallel", "--enable-code-coverage", "--xunit-output", str(debug)), end="")
    report = Path(swift(package, "test", "--show-codecov-path").strip())
    summary = coverage_summary(package, json.loads(report.read_text(encoding="utf-8")))
    print(f"Moon Prism line coverage passed at {summary}.")
    print(swift(package, *tests, "-c", "release", "--xunit-output", str(release)), end="")
    verify_runs(ElementTree.parse(debug), ElementTree.parse(release))


if __name__ == "__main__":
    source = Path(__file__).resolve().parents[1] / "Packages/MoonPrism"
    try:
        with TemporaryDirectory() as temporary:
            package = Path(temporary).resolve() / "MoonPrism"
            shutil.copytree(source, package, symlinks=True, ignore=shutil.ignore_patterns(".build", ".swiftpm"))
            if any(path.is_symlink() for path in package.rglob("*")):
                raise ValueError("MoonPrism needs self-contained files, without symlinks.")
            check(package)
    except (ElementTree.ParseError, KeyError, OSError, RuntimeError, TypeError, ValueError) as error:
        sys.exit(f"error: {error}")
