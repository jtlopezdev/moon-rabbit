# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
from tempfile import TemporaryDirectory
import unittest


PACKAGER = Path(__file__).resolve().with_name("package-app")
PREPARER = PACKAGER.with_name("prepare-swiftterm")


class PackageAppTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name) / "checkout"
        self.script = self.root / "scripts" / PACKAGER.name
        self.script.parent.mkdir(parents=True)
        shutil.copyfile(PACKAGER, self.script)
        shutil.copyfile(PREPARER, self.script.with_name(PREPARER.name))

        swiftterm = self.root / ".build/Dependencies/SwiftTerm"
        self.swiftterm_license = self.write_file(swiftterm / "LICENSE")
        self.fork_license = self.write_file(swiftterm / "LICENSE-MoonRabbit")
        self.fork_notice = self.write_file(swiftterm / "MOON-RABBIT.md")
        self.swiftterm_source = self.write_file(swiftterm / "Sources/SwiftTerm.swift")
        for path in (
            "Package.swift",
            "Plugins/Plugin.swift",
            "scripts/regen_unicode_width_data.py",
            "swifterm-terminfo",
        ):
            self.write_file(swiftterm / path)
        revision = self.commit_fixture(swiftterm)

        sparkle = self.root / ".build/SourcePackages/checkouts/Sparkle"
        self.sparkle_license = self.write_file(sparkle / "LICENSE")
        self.sparkle_source = self.write_file(sparkle / "Sparkle/SPUUpdater.m")
        self.sparkle_test_feed = self.write_file(sparkle / "Tests/Resources/testappcast.xml")
        self.sparkle_binary_fixtures = (
            "Tests/Resources/SparkleTestCodeSignApp.aar",
            "Tests/Resources/SparkleTestCodeSignApp.dmg",
            "Tests/Resources/SparkleTestCodeSignApp.tar",
            "Tests/Resources/SparkleTestCodeSignApp.tar.gz",
            "Tests/Resources/nested/SparkleTestCodeSignApp.zip",
            "Tests/Resources/test.pkg",
        )
        for fixture in self.sparkle_binary_fixtures:
            self.write_file(sparkle / fixture)
        sparkle_revision = self.commit_fixture(sparkle)
        lockfile = self.write_file(
            self.root / "MoonRabbit.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
        )
        lockfile.write_text(
            json.dumps({"pins": [{"identity": "sparkle", "state": {"revision": sparkle_revision}}]}),
            encoding="utf-8",
        )

        self.license = self.write_file(self.root / "LICENSE")
        self.notice = self.write_file(self.root / "LICENSES/Ghostty-MIT.txt")
        self.revision = self.root / "Config/SwiftTermRevision"
        self.revision.parent.mkdir()
        self.revision.write_text(revision, encoding="utf-8")
        (self.root / ".gitignore").write_text("/.build/\n", encoding="utf-8")
        self.commit = self.commit_fixture(self.root)

        self.app = Path(directory.name) / "Build Products/Moon Rabbit.app"
        self.executable = self.app / "Contents/MacOS/Moon Rabbit"
        self.executable.parent.mkdir(parents=True)
        self.executable.write_bytes(b"#!/bin/sh\nexit 0\n")
        self.executable.chmod(0o755)
        (self.app / "Contents/Info.plist").write_bytes(
            plistlib.dumps({"CFBundleExecutable": "Moon Rabbit"})
        )
        self.build_revision = self.app / "Contents/Resources/MoonRabbitBuildRevision.txt"
        self.write_file(self.build_revision).write_text(self.commit + "\n", encoding="utf-8")
        self.archive = Path(directory.name) / "Moon Rabbit preview.zip"

    def write_file(self, path):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(f"{path.name} fixture\n", encoding="utf-8")
        return path

    def commit_fixture(self, directory):
        def git(*args):
            return subprocess.check_output(
                ["git", "-C", directory, *args], text=True, timeout=10,
            )

        git("init", "--quiet")
        git("add", ".")
        git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.test",
            "commit", "--quiet", "--no-gpg-sign", "-m", "Fixture")
        return git("rev-parse", "HEAD")

    def package(self, archive=None):
        return subprocess.run(
            ["/bin/bash", self.script, self.app, archive or self.archive],
            capture_output=True, text=True, timeout=60,
        )

    def assert_packaged_contents(self, app_folder, licenses_folder, source_folder):
        executable = app_folder / self.app.name / "Contents/MacOS/Moon Rabbit"
        self.assertTrue(os.access(executable, os.X_OK))
        self.assertEqual(executable.read_bytes(), self.executable.read_bytes())
        packaged_revision = app_folder / self.app.name / "Contents/Resources" / self.build_revision.name
        self.assertEqual(packaged_revision.read_bytes(), self.build_revision.read_bytes())
        for path, original in (
            ("LICENSE", self.license),
            ("LICENSES/Ghostty-MIT.txt", self.notice),
            ("LICENSES/Sparkle.txt", self.sparkle_license),
            ("SwiftTerm-LICENSE.txt", self.swiftterm_license),
        ):
            with self.subTest(path=path):
                self.assertEqual((licenses_folder / path).read_bytes(), original.read_bytes())
        for path, original in (
            ("Source/Config/SwiftTermRevision", self.revision),
            ("Source/Vendor/SwiftTerm/LICENSE", self.swiftterm_license),
            ("Source/Vendor/SwiftTerm/LICENSE-MoonRabbit", self.fork_license),
            ("Source/Vendor/SwiftTerm/MOON-RABBIT.md", self.fork_notice),
            ("Source/Vendor/SwiftTerm/Sources/SwiftTerm.swift", self.swiftterm_source),
            ("Source/Vendor/SwiftTermRevision", self.revision),
            ("Source/Vendor/Sparkle/Sparkle/SPUUpdater.m", self.sparkle_source),
            ("Source/Vendor/Sparkle/Tests/Resources/testappcast.xml", self.sparkle_test_feed),
        ):
            with self.subTest(path=path):
                self.assertEqual((source_folder / path).read_bytes(), original.read_bytes())
        for fixture in self.sparkle_binary_fixtures:
            with self.subTest(fixture=fixture):
                archived = source_folder / "Source/Vendor/Sparkle" / fixture
                original = self.root / ".build/SourcePackages/checkouts/Sparkle" / fixture
                self.assertEqual(archived.read_bytes(), original.read_bytes())

    def test_zip_preserves_the_app_and_includes_notices_and_source(self):
        result = self.package()
        self.assertEqual(result.returncode, 0, result.stderr)

        extracted = self.archive.with_name("Unzipped")
        subprocess.run(["ditto", "-x", "-k", self.archive, extracted], check=True, timeout=10)
        self.assert_packaged_contents(extracted, extracted, extracted)

        source = extracted / "Source"
        prepared = subprocess.run(
            ["/bin/bash", source / "scripts" / PREPARER.name],
            env={**os.environ, "GIT_ALLOW_PROTOCOL": "file"},
            capture_output=True, text=True, timeout=10,
        )
        self.assertEqual(prepared.returncode, 0, prepared.stderr)
        dependency = source / ".build/Dependencies/SwiftTerm"
        self.assertEqual(
            (dependency / "Sources/SwiftTerm.swift").read_bytes(), self.swiftterm_source.read_bytes()
        )
        self.assertEqual(
            (dependency / ".moon-rabbit-pin").read_text().strip(), self.revision.read_text().strip()
        )

    def test_dmg_mounts_with_install_shortcut_and_separate_matching_source(self):
        image = self.archive.with_name("Moon Rabbit.dmg")
        result = self.package(image)
        self.assertEqual(result.returncode, 0, result.stderr)

        mount_point = image.with_name("mounted")
        mount_point.mkdir()
        subprocess.run(
            ["hdiutil", "attach", "-quiet", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount_point, image],
            check=True, timeout=45,
        )
        self.addCleanup(subprocess.run, ["hdiutil", "detach", "-quiet", mount_point], check=True, timeout=30)
        self.assertEqual((mount_point / "Applications").readlink(), Path("/Applications"))
        self.assertEqual(
            {entry.name for entry in mount_point.iterdir() if not entry.name.startswith(".")},
            {"Applications", "Licenses and Notices", "Moon Rabbit.app"},
        )
        source_zip = image.with_name("Moon Rabbit-source.zip")
        source_folder = image.with_name("Extracted source")
        subprocess.run(["ditto", "-x", "-k", source_zip, source_folder], check=True, timeout=10)
        self.assert_packaged_contents(mount_point, mount_point / "Licenses and Notices", source_folder)

    def test_missing_notice_leaves_an_existing_archive_intact(self):
        self.swiftterm_license.unlink()
        self.archive.write_bytes(b"existing archive")
        result = self.package()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("SwiftTerm license is missing", result.stderr)
        self.assertEqual(self.archive.read_bytes(), b"existing archive")

    def test_dirty_checkout_leaves_an_existing_archive_intact(self):
        self.revision.write_text("Uncommitted change\n", encoding="utf-8")
        self.archive.write_bytes(b"existing archive")
        result = self.package()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Package from the clean checkout", result.stderr)
        self.assertEqual(self.archive.read_bytes(), b"existing archive")

    def test_rejects_untracked_source_even_when_git_status_hides_it(self):
        subprocess.run(
            ["git", "-C", self.root, "config", "status.showUntrackedFiles", "no"],
            check=True, timeout=10,
        )
        self.write_file(self.root / "Sources/Untracked.swift")
        result = self.package()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Package from the clean checkout", result.stderr)
        self.assertFalse(self.archive.exists())

    def test_rejects_an_app_built_from_a_different_commit(self):
        self.expect_build_revision_rejected("a" * len(self.commit))

    def test_rejects_an_app_built_with_uncommitted_changes(self):
        self.expect_build_revision_rejected(self.commit + "-dirty")

    def test_rejects_an_app_with_unknown_build_revision(self):
        self.expect_build_revision_rejected("unknown")

    def test_rejects_an_app_without_a_build_revision(self):
        self.build_revision.unlink()
        result = self.package()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("App build revision is missing", result.stderr)
        self.assertFalse(self.archive.exists())

    def expect_build_revision_rejected(self, revision):
        self.build_revision.write_text(revision + "\n", encoding="utf-8")
        self.archive.write_bytes(b"existing archive")
        result = self.package()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("App build revision does not match", result.stderr)
        self.assertEqual(self.archive.read_bytes(), b"existing archive")

    def test_rejects_a_bundle_without_an_executable(self):
        self.executable.chmod(0o644)
        result = self.package()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Expected a built Moon Rabbit.app", result.stderr)
        self.assertFalse(self.archive.exists())
