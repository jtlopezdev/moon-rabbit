import os
from pathlib import Path
import plistlib
import shutil
import subprocess
from tempfile import TemporaryDirectory
import unittest


PACKAGER = Path(__file__).resolve().with_name("package-app")


class PackageAppTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.script = self.root / "scripts" / PACKAGER.name
        self.script.parent.mkdir()
        shutil.copyfile(PACKAGER, self.script)

        self.license = self.root / ".build/Dependencies/SwiftTerm/LICENSE"
        self.license.parent.mkdir(parents=True)
        self.license.write_text("SwiftTerm license fixture\n", encoding="utf-8")

        self.app = self.root / "Build Products/Moon Rabbit.app"
        self.executable = self.app / "Contents/MacOS/Moon Rabbit"
        self.executable.parent.mkdir(parents=True)
        self.executable.write_bytes(b"#!/bin/sh\nexit 0\n")
        self.executable.chmod(0o755)
        (self.app / "Contents/Info.plist").write_bytes(
            plistlib.dumps({"CFBundleExecutable": "Moon Rabbit"})
        )
        self.archive = self.root / "Moon Rabbit preview.zip"

    def package(self):
        return subprocess.run(
            ["/bin/bash", self.script, self.app, self.archive],
            capture_output=True, text=True, timeout=10,
        )

    def test_zip_preserves_the_app_executable_and_includes_the_notice(self):
        result = self.package()
        self.assertEqual(result.returncode, 0, result.stderr)

        extracted = self.root / "Unzipped"
        subprocess.run(["ditto", "-x", "-k", self.archive, extracted], check=True, timeout=10)
        executable = extracted / self.app.name / "Contents/MacOS/Moon Rabbit"
        self.assertTrue(os.access(executable, os.X_OK))
        self.assertEqual(executable.read_bytes(), self.executable.read_bytes())
        self.assertEqual((extracted / "SwiftTerm-LICENSE.txt").read_bytes(), self.license.read_bytes())

    def test_missing_notice_leaves_an_existing_archive_intact(self):
        self.license.unlink()
        self.archive.write_bytes(b"existing archive")
        result = self.package()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("SwiftTerm license is missing", result.stderr)
        self.assertEqual(self.archive.read_bytes(), b"existing archive")

    def test_rejects_a_bundle_without_an_executable(self):
        self.executable.chmod(0o644)
        result = self.package()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Expected a built Moon Rabbit.app", result.stderr)
        self.assertFalse(self.archive.exists())
