# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

from pathlib import Path
import subprocess

from script_fixture import ScriptCase, NONZERO


CHECK = Path(__file__).with_name("check-release-coverage")


class ReleaseCoverageTests(ScriptCase):
    def setUp(self):
        directory = self.temporary()
        self.executable = directory / "Moon Rabbit"
        self.log = directory / "sections.txt"

    def build(self, *flags, declaration=""):
        subprocess.run(
            ["xcrun", "clang", "-x", "c", "-", *flags, "-o", self.executable],
            input=declaration + "\nint main(void) { return 0; }\n",
            text=True, check=True, timeout=30,
        )

    def inspect(self, error=None):
        return self.command("bash", CHECK, self.executable, self.log, timeout=30,
                            status=0 if error is None else NONZERO, error=error)

    def test_clean_executable_keeps_its_inspection_log(self):
        self.build()
        self.inspect()
        self.assertIn("__text", self.log.read_text())

    def test_either_profile_counters_or_coverage_mapping_alone_blocks_release(self):
        marker = '__attribute__((section("__DATA,__llvm_covmap"))) int marker = 1;'
        for flags, declaration, present, absent in (
            (["-fprofile-instr-generate"], "", "__llvm_prf_cnts", "__llvm_covmap"),
            ([], marker, "__llvm_covmap", "__llvm_prf_cnts"),
        ):
            with self.subTest(section=present):
                self.build(*flags, declaration=declaration)
                result = self.inspect(present)
                self.assertIn(str(self.log), result.stderr)
                self.assertNotIn(absent, self.log.read_text())

    def test_non_object_cannot_pass_as_a_clean_executable(self):
        self.executable.write_text("not a Mach-O file")
        self.inspect(str(self.executable))
