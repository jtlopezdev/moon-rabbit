# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import os
from pathlib import Path
import subprocess

from script_fixture import ScriptCase, fixture


PACKAGER = Path(__file__).with_name("package-symbols").resolve()


class PackageSymbolsTests(ScriptCase):
    def setUp(self):
        self.directory = self.temporary()
        self.app = self.directory / "Moon Rabbit.app"
        self.executable = self.app / "Contents/MacOS/Moon Rabbit"
        self.executable.parent.mkdir(parents=True)
        self.commit = "a17ef05e703d11fc9e512dd1e8afddb39f542f4f"
        self.build_revision = fixture(self.app / "Contents/Resources/MoonRabbitBuildRevision.txt", self.commit + "\n")
        self.symbols = self.directory / "Original Symbols.dSYM"
        self.archive = self.directory / "Preview Symbols.zip"
        self.build_fixture(self.executable, self.symbols, 0)

    def build_fixture(self, executable, symbols, exit_status, *, debug_info=True):
        source = self.directory / "fixture.c"
        obj = source.with_suffix(".o")
        source.write_text(f"int main(void) {{ return {exit_status}; }}\n", encoding="utf-8")
        self.command("xcrun", "clang", "-arch", "arm64", "-g" if debug_info else "-g0",
                     "-c", source, "-o", obj, timeout=30)
        self.command("xcrun", "clang", "-arch", "arm64", obj, "-o", executable, timeout=30)
        self.command("xcrun", "dsymutil", executable, "-o", symbols, timeout=30,
                     env={**os.environ, "TMPDIR": str(self.directory)})

    def package(self, symbols=None, *, error=None):
        self.command("/bin/bash", PACKAGER, self.app, symbols or self.symbols, self.archive,
                     timeout=30, status=1 if error else 0, error=error)

    def test_zip_preserves_the_matched_symbols_and_records_the_build_identity(self):
        self.package()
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
        self.package(other_symbols, error="dSYM UUID does not match")
        self.assertEqual(self.archive.read_bytes(), b"existing archive")

    def expect_no_archive(self, message, symbols=None):
        self.package(symbols, error=message)
        self.assertFalse(self.archive.exists())

    def test_only_a_dsym_with_source_and_line_information_can_create_a_zip(self):
        self.expect_no_archive("Expected a Moon Rabbit dSYM", self.directory / "Missing.dSYM")

        dwarf = self.symbols / "Contents/Resources/DWARF/Moon Rabbit"
        for contents, message in (
            (b"invalid symbols\n", "Expected one arm64 UUID"),
            (self.executable.read_bytes(), "Expected a dSYM with source and line information"),
        ):
            with self.subTest(message=message):
                dwarf.write_bytes(contents)
                self.expect_no_archive(message)

        # A real matching UUID alone is insufficient, even in a dSYM bundle.
        empty_symbols = self.directory / "No Source Lines.dSYM"
        self.build_fixture(self.executable, empty_symbols, 0, debug_info=False)
        self.expect_no_archive("Expected a dSYM with source and line information", empty_symbols)

    def test_rejects_a_build_without_a_clean_source_commit(self):
        for revision in (None, "unknown", self.commit + "-dirty"):
            with self.subTest(revision=revision):
                if revision is None:
                    self.build_revision.unlink()
                else:
                    self.build_revision.write_text(revision + "\n", encoding="utf-8")
                self.expect_no_archive("Expected a clean app source commit")
