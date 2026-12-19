# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from xml.etree import ElementTree

from check_moon_prism import check_manifest, coverage_summary, verify_runs


class PrismTests(unittest.TestCase):
    def test_requires_an_independent_swift_6_library_before_resolution(self):
        manifest = {
            "name": "MoonPrism", "toolsVersion": {"_version": "6.0.0"},
            "swiftLanguageVersions": None, "dependencies": [],
            "products": [
                {"name": "MoonPrism", "type": {"library": ["automatic"]}, "targets": ["MoonPrism"]},
            ],
            "targets": [
                {"name": "MoonPrism", "type": "regular", "dependencies": [], "settings": []},
                {"name": "MoonPrismTests", "type": "test", "settings": [],
                 "dependencies": [{"byName": ["MoonPrism", None]}]},
            ],
        }
        check_manifest(manifest)
        for change in (
            {"toolsVersion": {"_version": "5.10.0"}},
            {"swiftLanguageVersions": ["5"]},
            {"dependencies": [{"fileSystem": ["../SwiftTerm"]}]},
            {"targets": manifest["targets"] + [{"name": "MoonRabbit", "type": "regular"}]},
            {"products": []},
        ):
            with self.subTest(change=change), self.assertRaises(ValueError):
                check_manifest(manifest | change)
        for setting in (
            {"tool": "linker", "kind": {"linkedFramework": {}}},
            {"tool": "swift", "kind": {"unsafeFlags": {"_0": ["-framework", "AppKit"]}}},
            {"tool": "swift", "kind": {"swiftLanguageMode": {"_0": "5"}}},
        ):
            manifest["targets"][0]["settings"] = [setting]
            with self.subTest(setting=setting), self.assertRaises(ValueError):
                check_manifest(manifest)

    def test_optimized_run_must_exercise_the_same_nonempty_suite_in_any_order(self):
        def run(*names):
            suite = ElementTree.Element("testsuite")
            for name in names:
                ElementTree.SubElement(suite, "testcase", classname="MoonPrismTests", name=name)
            return suite

        debug = run("advance", "follow")
        verify_runs(debug, run("follow", "advance"))
        skipped = run("advance", "follow")
        ElementTree.SubElement(skipped[1], "skipped")
        for optimized in (run(), run("advance"), run("follow", "follow"), skipped):
            with self.subTest(optimized=optimized), self.assertRaises(ValueError):
                verify_runs(debug, optimized)
        with self.assertRaises(ValueError):
            verify_runs(run(), run())

    def test_prism_coverage_uses_only_the_isolated_library_and_requires_every_source(self):
        with TemporaryDirectory() as directory:
            package = Path(directory).resolve()
            source = package / "Sources/MoonPrism"
            source.mkdir(parents=True)
            screen = source / "Screen.swift"
            screen.touch()
            other = source / "Follow.swift"
            other.touch()
            test = package / "Tests.swift"
            test.touch()

            def entry(path, covered, count=100):
                return {"filename": str(path), "summary": {"lines": {"count": count, "covered": covered}}}

            def summary(*files):
                return coverage_summary(package, {"data": [{"files": files}]})

            self.assertEqual(summary(entry(screen, 90), entry(other, 100), entry(test, 0)),
                             "95.00% (190/200 lines)")
            for error, entries in (
                ("missing from coverage", [entry(screen, 100), entry(test, 100)]),
                ("requires 90%", [entry(screen, 89), entry(other, 1000, 1000)]),
                ("requires 95%", [entry(screen, 90), entry(other, 99), entry(test, 1000, 1000)]),
                ("Duplicate", [entry(screen, 100), entry(screen, 100), entry(other, 100)]),
                ("No executable lines", [entry(screen, 0, 0), entry(other, 0, 0)]),
                ("integers", [entry(screen, True), entry(other, 100)]),
            ):
                with self.subTest(error=error), self.assertRaisesRegex(ValueError, error):
                    summary(*entries)
