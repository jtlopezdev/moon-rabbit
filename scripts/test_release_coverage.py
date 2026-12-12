# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest


CHECK = Path(__file__).with_name("check-release-coverage")


class ReleaseCoverageTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.executable = Path(directory.name) / "Moon Rabbit"
        self.log = Path(directory.name) / "sections.txt"

    def build(self, *flags, declaration=""):
        subprocess.run(
            ["xcrun", "clang", "-x", "c", "-", *flags, "-o", self.executable],
            input=declaration + "\nint main(void) { return 0; }\n",
            text=True, check=True, timeout=30,
        )

    def inspect(self):
        return subprocess.run(
            ["bash", CHECK, self.executable, self.log],
            text=True, capture_output=True, timeout=30,
        )

    def test_clean_executable_keeps_its_inspection_log(self):
        self.build()
        result = self.inspect()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("__text", self.log.read_text())

    def test_profile_counters_without_coverage_mapping_are_rejected(self):
        self.build("-fprofile-instr-generate")
        result = self.inspect()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("__llvm_prf_cnts", result.stderr)
        self.assertIn(str(self.log), result.stderr)
        self.assertNotIn("__llvm_covmap", self.log.read_text())

    def test_coverage_mapping_without_profile_counters_is_rejected(self):
        self.build(declaration='__attribute__((section("__DATA,__llvm_covmap"))) int marker = 1;')
        result = self.inspect()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("__llvm_covmap", result.stderr)
        self.assertNotIn("__llvm_prf_cnts", self.log.read_text())

    def test_non_object_cannot_pass_as_a_clean_executable(self):
        self.executable.write_text("not a Mach-O file")
        result = self.inspect()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(str(self.executable), result.stderr)
