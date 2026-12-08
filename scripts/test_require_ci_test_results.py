# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest


VERIFIER = Path(__file__).resolve().with_name("require_ci_test_results.py")
QUALITY_RECORDS = (
    "coverage.json",
    "test-batches/Tests-001",
    "Tests-001.xcresult/Info.plist",
    "test-batches/Tests-002",
    "Tests-002.xcresult/Info.plist",
    "release-test-selection",
    "Tests-Release.xcresult/Info.plist",
)
SMOKE_RECORDS = ("test-selection", "Tests.xcresult/Info.plist")


class CITestEvidenceTests(unittest.TestCase):
    def setUp(self):
        temporary = TemporaryDirectory(prefix="moon-rabbit-ci-results.")
        self.addCleanup(temporary.cleanup)
        self.results = Path(temporary.name) / "run evidence"
        self.results.mkdir()

    def populate(self, records):
        for name in records:
            path = self.results / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b"record\n")

    def verify(self, kind, path=None):
        return subprocess.run(
            [sys.executable, "-B", VERIFIER, kind, self.results if path is None else path],
            capture_output=True, text=True, timeout=10,
        )

    def assert_rejected(self, result, missing):
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn(missing, result.stderr)

    def test_no_results_path_is_rejected(self):
        for kind in ("quality", "smoke"):
            with self.subTest(kind=kind):
                self.assert_rejected(self.verify(kind, ""), "results directory")
                self.assert_rejected(self.verify(kind, self.results / "missing"), "missing")

    def test_quality_requires_coverage_debug_batches_and_release_results(self):
        self.assert_rejected(self.verify("quality"), "coverage.json")
        self.populate([name for name in QUALITY_RECORDS if not name.startswith("test-batches/")])
        self.assert_rejected(self.verify("quality"), "Debug batch")

    def test_quality_rejects_a_missing_result_for_any_selected_batch(self):
        self.populate(QUALITY_RECORDS)
        (self.results / "Tests-002.xcresult/Info.plist").unlink()
        self.assert_rejected(self.verify("quality"), "Tests-002.xcresult/Info.plist")

    def test_quality_rejects_empty_records(self):
        self.populate(QUALITY_RECORDS)
        for name in QUALITY_RECORDS:
            with self.subTest(name=name):
                (self.results / name).write_bytes(b"")
                self.assert_rejected(self.verify("quality"), name)
                self.populate([name])

    def test_quality_passes_without_the_optional_smoke_records(self):
        self.populate(QUALITY_RECORDS)
        result = self.verify("quality")
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_selected_smoke_requires_its_own_selection_and_result(self):
        self.populate(QUALITY_RECORDS)
        self.assert_rejected(self.verify("smoke"), "test-selection")
        self.populate(SMOKE_RECORDS[:1])
        self.assert_rejected(self.verify("smoke"), "Tests.xcresult/Info.plist")
        self.populate(SMOKE_RECORDS)
        (self.results / "Tests.xcresult/Info.plist").write_bytes(b"")
        self.assert_rejected(self.verify("smoke"), "Tests.xcresult/Info.plist")
        self.populate(SMOKE_RECORDS)
        result = self.verify("smoke")
        self.assertEqual(result.returncode, 0, result.stderr)
