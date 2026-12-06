# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest


PACKAGER = Path(__file__).with_name("package-symbols").resolve()


class PackageSymbolsTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.directory = Path(directory.name)
        self.app = self.directory / "Moon Rabbit.app"
        self.executable = self.app / "Contents/MacOS/Moon Rabbit"
        self.executable.parent.mkdir(parents=True)
        self.build_revision = self.app / "Contents/Resources/MoonRabbitBuildRevision.txt"
        self.build_revision.parent.mkdir()
        self.commit = "a17ef05e703d11fc9e512dd1e8afddb39f542f4f"
        self.build_revision.write_text(self.commit + "\n", encoding="utf-8")
        self.symbols = self.directory / "Original Symbols.dSYM"
        self.archive = self.directory / "Preview Symbols.zip"
        self.build_fixture(self.executable, self.symbols, 0)

    def build_fixture(self, executable, symbols, exit_status, *, debug_info=True):
        source = self.directory / "fixture.c"
        obj = source.with_suffix(".o")
        source.write_text(f"int main(void) {{ return {exit_status}; }}\n", encoding="utf-8")
        subprocess.run(
            ["xcrun", "clang", "-arch", "arm64", "-g" if debug_info else "-g0", "-c", source, "-o", obj],
            check=True, capture_output=True, timeout=30,
        )
        subprocess.run(
            ["xcrun", "clang", "-arch", "arm64", obj, "-o", executable],
            check=True, capture_output=True, timeout=30,
        )
        subprocess.run(
            ["xcrun", "dsymutil", executable, "-o", symbols],
            check=True, capture_output=True, timeout=30,
            env={**os.environ, "TMPDIR": str(self.directory)},
        )

    def package(self, symbols=None):
        return subprocess.run(
            ["/bin/bash", PACKAGER, self.app, symbols or self.symbols, self.archive],
            capture_output=True, text=True, timeout=30,
        )

    def test_zip_preserves_the_matched_symbols_and_records_the_build_identity(self):
        result = self.package()
        self.assertEqual(result.returncode, 0, result.stderr)

        extracted = self.directory / "Extracted Symbols"
        subprocess.run(["ditto", "-x", "-k", self.archive, extracted], check=True, timeout=30)
        self.assertEqual(
            sorted(path.name for path in extracted.iterdir()),
            ["Moon Rabbit.app.dSYM", "build-info.txt"],
        )
        dwarf = "Contents/Resources/DWARF/Moon Rabbit"
        archived_dwarf = extracted / "Moon Rabbit.app.dSYM" / dwarf
        self.assertEqual(archived_dwarf.read_bytes(), (self.symbols / dwarf).read_bytes())
        uuid = subprocess.check_output(
            ["xcrun", "dwarfdump", "--uuid", self.executable], text=True, timeout=30,
        ).split()[1]
        self.assertEqual(
            (extracted / "build-info.txt").read_text(encoding="utf-8").splitlines(),
            [f"source_commit={self.commit}", f"executable_uuid={uuid}", "architecture=arm64"],
        )

    def test_rejects_symbols_from_a_different_executable_and_preserves_existing_zip(self):
        other = self.directory / "Different Build"
        other.mkdir()
        other_symbols = other / "Different Symbols.dSYM"
        self.build_fixture(other / self.executable.name, other_symbols, 1)
        self.archive.write_bytes(b"existing archive")
        result = self.package(other_symbols)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("dSYM UUID does not match", result.stderr)
        self.assertEqual(self.archive.read_bytes(), b"existing archive")

    def test_rejects_missing_symbols(self):
        result = self.package(self.directory / "Missing.dSYM")
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Expected a Moon Rabbit dSYM", result.stderr)
        self.assertFalse(self.archive.exists())

    def test_rejects_symbols_without_a_binary_uuid(self):
        dwarf = self.symbols / "Contents/Resources/DWARF/Moon Rabbit"
        dwarf.write_text("invalid symbols\n", encoding="utf-8")
        result = self.package()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Expected one arm64 UUID", result.stderr)
        self.assertFalse(self.archive.exists())

    def test_rejects_the_app_executable_in_place_of_its_dsym(self):
        dwarf = self.symbols / "Contents/Resources/DWARF/Moon Rabbit"
        dwarf.write_bytes(self.executable.read_bytes())
        result = self.package()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Expected a dSYM with source and line information", result.stderr)
        self.assertFalse(self.archive.exists())

    def test_rejects_a_matching_dsym_without_source_debug_information(self):
        empty_symbols = self.directory / "No Source Lines.dSYM"
        self.build_fixture(self.executable, empty_symbols, 0, debug_info=False)
        result = self.package(empty_symbols)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Expected a dSYM with source and line information", result.stderr)
        self.assertFalse(self.archive.exists())

    def test_rejects_a_build_without_a_clean_source_commit(self):
        for revision in (None, "unknown", self.commit + "-dirty"):
            with self.subTest(revision=revision):
                if revision is None:
                    self.build_revision.unlink()
                else:
                    self.build_revision.write_text(revision + "\n", encoding="utf-8")
                result = self.package()
                self.assertEqual(result.returncode, 1, result.stderr)
                self.assertIn("Expected a clean app source commit", result.stderr)
                self.assertFalse(self.archive.exists())
