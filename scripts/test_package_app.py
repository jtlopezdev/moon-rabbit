# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import hashlib
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
from tempfile import TemporaryDirectory
import unittest

from git_fixture import git, git_fixture_environment
from test_quality_workflow import run_step


PACKAGER = Path(__file__).resolve().with_name("package-app")
PREPARER = PACKAGER.with_name("prepare-swiftterm")
INTEGRITY = PACKAGER.with_name("swiftterm-integrity")


def write_file(path):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(f"{path.name} fixture\n", encoding="utf-8")
    return path


def commit_fixture(directory):
    git(directory, "init", "--quiet", "--template=")
    git(directory, "add", ".")
    git(directory, "commit", "--quiet", "--no-gpg-sign", "-m", "Fixture")
    return git(directory, "rev-parse", "HEAD").strip()


class PackageAppTests(unittest.TestCase):
    sparkle_binary_fixtures = (
        "Tests/Resources/SparkleTestCodeSignApp.aar",
        "Tests/Resources/SparkleTestCodeSignApp.dmg",
        "Tests/Resources/SparkleTestCodeSignApp.tar",
        "Tests/Resources/SparkleTestCodeSignApp.tar.gz",
        "Tests/Resources/nested/SparkleTestCodeSignApp.zip",
        "Tests/Resources/test.pkg",
    )
    prism_files = (
        "Package.swift", "LICENSE", "LICENSES/MIT-0.txt", "README.md",
        "Sources/MoonPrism/Screen.swift", "Tests/MoonPrismTests/ScreenTests.swift",
    )

    @classmethod
    def setUpClass(cls):
        # Build the three synthetic Git histories once, then give each case a private checkout.
        directory = TemporaryDirectory()
        cls.addClassCleanup(directory.cleanup)
        cls.template = Path(directory.name) / "checkout"
        cls.offline_archive = Path(directory.name) / "Offline.zip"
        scripts = cls.template / "scripts"
        scripts.mkdir(parents=True)
        for script in (PACKAGER, PREPARER, INTEGRITY, PACKAGER.with_name("stamp-build-revision")):
            shutil.copyfile(script, scripts / script.name)

        swiftterm = cls.template / ".build/Dependencies/SwiftTerm"
        for path in (
            "LICENSE", "LICENSE-MoonRabbit", "MOON-RABBIT.md", "Sources/SwiftTerm.swift", "Package.swift",
            "Plugins/Plugin.swift", "scripts/regen_unicode_width_data.py", "swifterm-terminfo",
        ):
            write_file(swiftterm / path)
        revision = commit_fixture(swiftterm) + "\n"
        (swiftterm / ".moon-rabbit-pin").write_text(revision, encoding="utf-8")
        write_file(cls.template / "Config/SwiftTermRevision").write_text(revision, encoding="utf-8")

        sparkle = cls.template / ".build/SourcePackages/checkouts/Sparkle"
        for path in ("LICENSE", "Sparkle/SPUUpdater.m", "Tests/Resources/testappcast.xml", *cls.sparkle_binary_fixtures):
            write_file(sparkle / path)
        sparkle_revision = commit_fixture(sparkle)
        lockfile = write_file(
            cls.template / "MoonRabbit.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
        )
        lockfile.write_text(
            json.dumps({"pins": [{"identity": "sparkle", "state": {"revision": sparkle_revision}}]}),
            encoding="utf-8",
        )
        write_file(cls.template / "LICENSE")
        write_file(cls.template / "LICENSES/Ghostty-MIT.txt")
        for path in cls.prism_files:
            write_file(cls.template / "Packages/MoonPrism" / path)
        (cls.template / ".gitignore").write_text("/.build/\n", encoding="utf-8")
        cls.commit = commit_fixture(cls.template)

    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.environment = git_fixture_environment()
        self.root = shutil.copytree(self.template, Path(directory.name) / "checkout", symlinks=True)
        self.script = self.root / "scripts" / PACKAGER.name
        self.swiftterm = self.root / ".build/Dependencies/SwiftTerm"
        self.swiftterm_license = self.swiftterm / "LICENSE"
        self.fork_license = self.swiftterm / "LICENSE-MoonRabbit"
        self.fork_notice = self.swiftterm / "MOON-RABBIT.md"
        self.swiftterm_source = self.swiftterm / "Sources/SwiftTerm.swift"
        self.original_source = self.swiftterm_source.read_bytes()
        sparkle = self.root / ".build/SourcePackages/checkouts/Sparkle"
        self.sparkle_license = sparkle / "LICENSE"
        self.sparkle_source = sparkle / "Sparkle/SPUUpdater.m"
        self.sparkle_test_feed = sparkle / "Tests/Resources/testappcast.xml"
        self.license = self.root / "LICENSE"
        self.notice = self.root / "LICENSES/Ghostty-MIT.txt"
        self.prism = [self.root / "Packages/MoonPrism" / path for path in self.prism_files]
        self.revision = self.root / "Config/SwiftTermRevision"

        self.app = Path(directory.name) / "Build Products/Moon Rabbit.app"
        self.executable = self.app / "Contents/MacOS/Moon Rabbit"
        self.executable.parent.mkdir(parents=True)
        self.executable.write_bytes(b"#!/bin/sh\nexit 0\n")
        self.executable.chmod(0o755)
        (self.app / "Contents/Info.plist").write_bytes(
            plistlib.dumps({"CFBundleExecutable": "Moon Rabbit"})
        )
        self.build_revision = self.app / "Contents/Resources/MoonRabbitBuildRevision.txt"
        write_file(self.build_revision).write_text(self.commit + "\n", encoding="utf-8")
        self.archive = Path(directory.name) / "Moon Rabbit preview.zip"

    def package(self, archive=None):
        return subprocess.run(
            ["/bin/bash", self.script, self.app, archive or self.archive],
            cwd=self.archive.parent, env=self.environment, capture_output=True, text=True, timeout=60,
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
        for original in self.prism:
            archived = source_folder / "Source" / original.relative_to(self.root)
            self.assertEqual(archived.read_bytes(), original.read_bytes())
        manifest = source_folder / "Source/Vendor/SwiftTerm.mtree"
        self.assertTrue(manifest.is_file())
        self.assertIn(hashlib.sha256(self.original_source).hexdigest(), manifest.read_text())
        for fixture in self.sparkle_binary_fixtures:
            with self.subTest(fixture=fixture):
                archived = source_folder / "Source/Vendor/Sparkle" / fixture
                original = self.root / ".build/SourcePackages/checkouts/Sparkle" / fixture
                self.assertEqual(archived.read_bytes(), original.read_bytes())

    def extract_zip(self, archive):
        extracted = self.archive.with_name("Unzipped")
        subprocess.run(["ditto", "-x", "-k", archive, extracted], check=True, timeout=10)
        return extracted / "Source"

    def offline_source(self):
        # Reuse the original ZIP only. Changes to extracted files stay inside the test.
        if not self.offline_archive.exists():
            result = self.package(self.offline_archive)
            self.assertEqual(result.returncode, 0, result.stderr)
        return self.extract_zip(self.offline_archive)

    def prepare_offline(self, source):
        return subprocess.run(
            ["/bin/bash", source / "scripts" / PREPARER.name],
            env=self.environment, capture_output=True, text=True, timeout=10,
        )

    def test_relative_zip_preserves_the_app_and_includes_notices_and_source(self):
        self.build_revision.unlink()
        self.stamp()
        result = self.package(self.archive.name)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(self.archive.is_file())
        source = self.extract_zip(self.archive)
        self.assert_packaged_contents(source.parent, source.parent, source.parent)

    def accessibility_products(self):
        directory = self.archive.parent / "accessibility"
        name = "Moon Rabbit Accessibility"
        app = directory / f"{name}.app"
        shutil.copytree(self.app, app)
        executable = app / "Contents/MacOS" / name
        executable.with_name("Moon Rabbit").rename(executable)
        runner = write_file(directory / "MoonRabbitUITests-Runner.app/Contents/MacOS/runner")
        runner.chmod(0o755)
        for filename in ("all", "group-1", "group-2", "tests.json"):
            write_file(directory / filename)
        return directory

    def test_rejects_packaging_the_ui_test_runner(self):
        products = self.accessibility_products()
        for output in (self.archive, self.archive.with_suffix(".dmg")):
            with self.subTest(output=output):
                result = subprocess.run(
                    ["/bin/bash", self.script, "--accessibility", products, output],
                    env=self.environment, capture_output=True, text=True, timeout=60,
                )
                self.assertEqual(result.returncode, 2, result.stderr)
                self.assertFalse(output.exists())

    def test_sequoia_handoff_preserves_the_app_with_matching_source(self):
        directory = self.archive.parent
        output = directory / "outputs"
        filename = "moon-rabbit-sequoia-2.zip"
        result = run_step(
            "Archive the checked Release app for Sequoia", cwd=self.root, RUNNER_TEMP=directory,
            GITHUB_OUTPUT=output, GITHUB_SHA=self.commit, GITHUB_RUN_ATTEMPT="2",
            RELEASE_APP=self.app, **self.environment,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(output.read_text(), f"name={filename}\n")
        extracted = directory / "Handoff"
        subprocess.run(["ditto", "-x", "-k", directory / filename, extracted], check=True, timeout=10)
        self.assert_packaged_contents(extracted, extracted, extracted)

    def prepared_zip(self):
        source = self.offline_source()
        prepared = self.prepare_offline(source)
        self.assertEqual(prepared.returncode, 0, prepared.stderr)
        return source, source / ".build/Dependencies/SwiftTerm"

    def expect_offline_rejection(self, source):
        result = self.prepare_offline(source)
        self.assertNotEqual(result.returncode, 0, result.stderr)
        self.assertIn("SwiftTerm", result.stderr)
        self.assertRegex(result.stderr.lower(), r"move|restore|extract")

    def test_offline_preparation_reuses_the_cache_across_finder_and_xcode_changes(self):
        source, dependency = self.prepared_zip()
        identity = dependency.stat().st_ino
        xcode = dependency / ".swiftpm/xcode"
        xcode.mkdir(parents=True)
        xcode_identity = xcode.stat().st_ino
        for _ in range(2):
            repeated = self.prepare_offline(source)
            self.assertEqual(repeated.returncode, 0, repeated.stderr)
            self.assertEqual(xcode.stat().st_ino, xcode_identity)
        (source / "Vendor/SwiftTerm/Sources/.DS_Store").write_bytes(b"finder")
        (dependency / "Sources/.DS_Store").write_bytes(b"finder")
        repeated = self.prepare_offline(source)
        self.assertEqual(repeated.returncode, 0, repeated.stderr)
        self.assertEqual(dependency.stat().st_ino, identity)
        self.assertEqual(
            (dependency / "Sources/SwiftTerm.swift").read_bytes(), self.original_source
        )
        self.assertEqual(
            (dependency / ".moon-rabbit-pin").read_text().strip(), self.revision.read_text().strip()
        )

    def test_offline_preparation_preserves_files_in_the_generated_directories(self):
        source, dependency = self.prepared_zip()
        swiftpm = dependency / ".swiftpm"
        (swiftpm / "xcode").mkdir(parents=True)
        for path in (swiftpm / "local", swiftpm / "xcode/.hidden"):
            with self.subTest(path=path):
                path.write_bytes(b"local changes")
                self.expect_offline_rejection(source)
                self.assertEqual(path.read_bytes(), b"local changes")
                path.unlink()

    def test_offline_preparation_rejects_links_in_place_of_empty_directories(self):
        source, dependency = self.prepared_zip()
        outside = source / "outside"
        (outside / "xcode").mkdir(parents=True)
        swiftpm = dependency / ".swiftpm"
        for path, target in ((swiftpm, outside), (swiftpm / "xcode", outside / "xcode"),
                             (swiftpm / "xcode/link", outside)):
            with self.subTest(path=path):
                path.parent.mkdir(parents=True, exist_ok=True)
                path.symlink_to(target)
                self.expect_offline_rejection(source)
                self.assertEqual(path.readlink(), target)
                path.unlink()

    def test_offline_preparation_rejects_missing_manifest_or_changed_vendor_files(self):
        original = self.offline_source()
        for change, path, contents in (
            ("missing manifest", "SwiftTerm.mtree", None),
            ("missing revision", "SwiftTermRevision", None),
            ("wrong revision", "SwiftTermRevision", b"0" * 40),
            ("changed", "SwiftTerm/Sources/SwiftTerm.swift", b"modified"),
            ("extra", "SwiftTerm/Sources/Extra.swift", b"extra"),
            ("deleted", "SwiftTerm/Sources/SwiftTerm.swift", None),
        ):
            with self.subTest(change=change):
                source = shutil.copytree(original, original.with_name(change))
                target = source / "Vendor" / path
                if contents is None:
                    target.unlink(missing_ok=True)
                else:
                    target.write_bytes(contents)
                self.expect_offline_rejection(source)
                self.assertFalse((source / ".build/Dependencies/SwiftTerm").exists())

    def test_offline_preparation_checks_the_vendor_even_with_a_prepared_copy(self):
        source, dependency = self.prepared_zip()
        vendor = source / "Vendor/SwiftTerm/Sources/SwiftTerm.swift"
        vendor.write_bytes(b"local changes")
        self.expect_offline_rejection(source)
        self.assertEqual(vendor.read_bytes(), b"local changes")
        self.assertEqual((dependency / "Sources/SwiftTerm.swift").read_bytes(), self.original_source)

    def test_a_different_offline_subset_at_the_same_pin_requires_a_fresh_copy(self):
        source, dependency = self.prepared_zip()
        # An updated source archive may include more files from the same pinned revision.
        write_file(source / "Vendor/SwiftTerm/Sources/Extra.swift")
        with (source / "Vendor/SwiftTerm.mtree").open("w") as inventory:
            subprocess.run(
                ["bash", "-c", 'source scripts/swiftterm-integrity && '
                 'swiftterm_manifest Vendor/SwiftTerm "$(cat Config/SwiftTermRevision)"'],
                cwd=source, env=self.environment, stdout=inventory, check=True, timeout=10,
            )
        self.expect_offline_rejection(source)
        self.assertFalse((dependency / "Sources/Extra.swift").exists())

    def test_offline_preparation_preserves_working_and_staged_changes(self):
        source, dependency = self.prepared_zip()
        changed = dependency / "Sources/SwiftTerm.swift"
        changed.write_bytes(b"local changes")
        self.expect_offline_rejection(source)
        self.assertEqual(changed.read_bytes(), b"local changes")
        (dependency / ".swiftpm/xcode").mkdir(parents=True)
        self.expect_offline_rejection(source)
        self.assertEqual(changed.read_bytes(), b"local changes")
        self.stage_swiftterm_change(dependency)
        self.expect_offline_rejection(source)
        self.assert_stage_preserved(dependency)

    def stage_swiftterm_change(self, dependency):
        source = dependency / "Sources/SwiftTerm.swift"
        source.write_bytes(b"staged change")
        git(dependency, "add", "Sources/SwiftTerm.swift")
        source.write_bytes(self.original_source)

    def assert_stage_preserved(self, dependency):
        self.assertEqual(git(dependency, "show", ":Sources/SwiftTerm.swift"), "staged change")
        self.assertEqual((dependency / "Sources/SwiftTerm.swift").read_bytes(), self.original_source)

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

    def expect_archive_preserved(self, message):
        self.archive.write_bytes(b"existing archive")
        result = self.package()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn(message, result.stderr)
        self.assertEqual(self.archive.read_bytes(), b"existing archive")

    def test_packaging_errors_leave_an_existing_archive_intact(self):
        license_contents = self.swiftterm_license.read_bytes()
        self.swiftterm_license.unlink()
        self.expect_archive_preserved("SwiftTerm license is missing")
        self.swiftterm_license.write_bytes(license_contents)
        self.revision.write_text("Uncommitted change\n", encoding="utf-8")
        self.expect_archive_preserved("Package from the clean checkout")

    def test_rejects_untracked_source_even_when_git_status_hides_it(self):
        git(self.root, "config", "status.showUntrackedFiles", "no")
        write_file(self.root / "Sources/Untracked.swift")
        result = self.package()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Package from the clean checkout", result.stderr)
        self.assertFalse(self.archive.exists())

    def expect_swiftterm_rejected(self):
        self.archive.write_bytes(b"existing archive")
        result = self.package()
        self.assertNotEqual(result.returncode, 0, result.stderr)
        self.assertIn("SwiftTerm", result.stderr)
        self.assertIn("move", result.stderr.lower())
        self.assertEqual(self.archive.read_bytes(), b"existing archive")

    def stamp(self):
        subprocess.run(
            ["bash", self.script.with_name("stamp-build-revision"), self.build_revision],
            env=self.environment, check=True, timeout=10,
        )

    def test_restoring_swiftterm_after_build_does_not_clear_a_dirty_stamp(self):
        self.swiftterm_source.write_text("// local change\n")
        self.stamp()
        self.swiftterm_source.write_bytes(self.original_source)
        result = self.package()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.build_revision.read_text().strip(), self.commit + "-dirty")
        self.assertFalse(self.archive.exists())

    def test_packaging_rejects_an_export_ignored_source_before_making_the_manifest(self):
        attributes = self.swiftterm / ".git/info/attributes"
        write_file(attributes).write_text("Sources/SwiftTerm.swift export-ignore\n")
        self.archive.write_bytes(b"existing archive")
        result = self.package()
        self.assertNotEqual(result.returncode, 0, result.stderr)
        self.assertIn("SwiftTerm", result.stderr)
        self.assertEqual(self.archive.read_bytes(), b"existing archive")

    def test_rejects_a_swiftterm_marker_that_disagrees_with_head(self):
        (self.swiftterm / ".moon-rabbit-pin").write_text("0" * 40)
        self.expect_swiftterm_rejected()

    def test_rejects_untracked_swiftterm_source(self):
        added = write_file(self.swiftterm / "Sources/Extra.swift")
        original = added.read_bytes()
        self.expect_swiftterm_rejected()
        self.assertEqual(added.read_bytes(), original)

    def test_rejects_staged_swiftterm_edits_even_when_working_files_match_head(self):
        self.stage_swiftterm_change(self.swiftterm)
        self.expect_swiftterm_rejected()
        self.assert_stage_preserved(self.swiftterm)

    def test_rejects_a_different_swiftterm_commit_despite_matching_marker(self):
        git(self.swiftterm, "commit", "--quiet", "--no-gpg-sign", "--allow-empty", "-m", "Wrong revision")
        self.expect_swiftterm_rejected()

    def test_packaging_requires_a_matching_clean_build_revision(self):
        self.build_revision.unlink()
        result = self.package()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("App build revision is missing", result.stderr)
        self.assertFalse(self.archive.exists())
        for revision in ("a" * len(self.commit), self.commit + "-dirty", "unknown"):
            with self.subTest(revision=revision):
                self.build_revision.write_text(revision + "\n", encoding="utf-8")
                self.expect_archive_preserved("App build revision does not match")

    def test_rejects_a_bundle_without_an_executable(self):
        self.executable.chmod(0o644)
        result = self.package()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Expected a built Moon Rabbit.app", result.stderr)
        self.assertFalse(self.archive.exists())
