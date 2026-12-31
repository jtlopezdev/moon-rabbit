# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
from tempfile import TemporaryDirectory

from git_fixture import git, git_fixture_environment
from script_fixture import ScriptCase, copy_scripts, fixture


def write_file(path, **options):
    return fixture(path, f"{path.name} fixture\n", **options)


def commit_fixture(directory):
    git(directory, "init", "--quiet", "--template=")
    git(directory, "add", ".")
    git(directory, "commit", "--quiet", "--no-gpg-sign", "-m", "Fixture")
    return git(directory, "rev-parse", "HEAD").strip()


class PackageAppTests(ScriptCase):
    sparkle_files = (
        "LICENSE", "Sparkle/SPUUpdater.m", "Tests/Resources/testappcast.xml",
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
        # Build both synthetic Git histories once, then give each case a private checkout.
        template = TemporaryDirectory()
        cls.addClassCleanup(template.cleanup)
        cls.template = Path(template.name) / "checkout"
        copy_scripts(cls.template, "package-app", "git-environment", "stamp-build-revision")

        sparkle = cls.template / ".build/SourcePackages/checkouts/Sparkle"
        for path in cls.sparkle_files:
            write_file(sparkle / path)
        sparkle_revision = commit_fixture(sparkle)
        pin = {"identity": "sparkle", "state": {"revision": sparkle_revision}}
        lockfile = cls.template / "MoonRabbit.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
        fixture(lockfile, json.dumps({"pins": [pin]}))
        write_file(cls.template / "LICENSE")
        write_file(cls.template / "LICENSES/Ghostty-MIT.txt")
        for path in cls.prism_files:
            write_file(cls.template / "Packages/MoonPrism" / path)
        (cls.template / ".gitignore").write_text("/.build/\n", encoding="utf-8")
        cls.commit = commit_fixture(cls.template)

    def setUp(self):
        directory = self.temporary()
        self.environment = git_fixture_environment()
        self.root = shutil.copytree(self.template, directory / "checkout", symlinks=True)
        self.script = self.root / "scripts/package-app"
        self.engine = self.root / "Packages/MoonPrism"
        self.source = self.engine / "Sources/MoonPrism/Screen.swift"
        self.sparkle = self.root / ".build/SourcePackages/checkouts/Sparkle"

        self.app = directory / "Build Products/Moon Rabbit.app"
        contents = self.app / "Contents"
        self.executable = fixture(contents / "MacOS/Moon Rabbit", "#!/bin/sh\nexit 0\n", mode=0o755)
        fixture(contents / "Info.plist", plistlib.dumps({"CFBundleExecutable": "Moon Rabbit"}))
        self.build_revision = fixture(contents / "Resources/MoonRabbitBuildRevision.txt", self.commit + "\n")
        self.archive = directory / "Moon Rabbit preview.zip"

    def package(self, archive=None, *, status=0, error=None):
        return self.command("/bin/bash", self.script, self.app, archive or self.archive, cwd=self.archive.parent,
                            env=self.environment, timeout=60, status=status, error=error)

    def assert_packaged_contents(self, app_folder, licenses_folder, source_folder):
        executable = app_folder / self.app.name / "Contents/MacOS/Moon Rabbit"
        self.assertTrue(os.access(executable, os.X_OK))
        self.assertEqual(executable.read_bytes(), self.executable.read_bytes())
        packaged_revision = app_folder / self.app.name / "Contents/Resources" / self.build_revision.name
        self.assertEqual(packaged_revision.read_bytes(), self.build_revision.read_bytes())
        for path, original in (
            ("LICENSE", self.root / "LICENSE"),
            ("LICENSES/Ghostty-MIT.txt", self.root / "LICENSES/Ghostty-MIT.txt"),
            ("LICENSES/Sparkle.txt", self.sparkle / "LICENSE"),
            ("LICENSES/MoonPrism.txt", self.engine / "LICENSE"),
        ):
            with self.subTest(path=path):
                self.assertEqual((licenses_folder / path).read_bytes(), original.read_bytes())
        source = source_folder / "Source"
        vendor = source / "Vendor"
        for original, archived, files in (
            (self.engine, source / "Packages/MoonPrism", self.prism_files),
            (self.sparkle, vendor / "Sparkle", self.sparkle_files),
        ):
            for path in files:
                with self.subTest(path=archived / path):
                    self.assertEqual((archived / path).read_bytes(), (original / path).read_bytes())
        self.assertEqual({path.name for path in vendor.iterdir()}, {"Sparkle"})

    def extract_zip(self, archive):
        extracted = self.archive.with_name("Unzipped")
        self.command("ditto", "-x", "-k", archive, extracted)
        return extracted / "Source"

    def test_relative_zip_preserves_the_app_and_includes_notices_and_source(self):
        self.build_revision.unlink()
        self.stamp()
        self.package(self.archive.name)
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
        write_file(directory / "MoonRabbitUITests-Runner.app/Contents/MacOS/runner", mode=0o755)
        for filename in ("all", "group-1", "group-2", "tests.json"):
            write_file(directory / filename)
        return directory

    def test_rejects_packaging_the_ui_test_runner(self):
        products = self.accessibility_products()
        for output in (self.archive, self.archive.with_suffix(".dmg")):
            with self.subTest(output=output):
                self.command("/bin/bash", self.script, "--accessibility", products, output,
                             env=self.environment, status=2, timeout=60)
                self.assertFalse(output.exists())

    def test_sequoia_handoff_preserves_the_app_with_matching_source(self):
        directory = self.archive.parent
        output = directory / "outputs"
        filename = "moon-rabbit-sequoia-2.zip"
        self.run_step(
            "Archive the checked Release app for Sequoia", cwd=self.root, RUNNER_TEMP=directory,
            GITHUB_OUTPUT=output, GITHUB_SHA=self.commit, GITHUB_RUN_ATTEMPT="2",
            RELEASE_APP=self.app, **self.environment,
        )
        self.assertEqual(output.read_text(), f"name={filename}\n")
        extracted = directory / "Handoff"
        self.command("ditto", "-x", "-k", directory / filename, extracted)
        self.assert_packaged_contents(extracted, extracted, extracted)

    def test_dmg_mounts_with_install_shortcut_and_separate_matching_source(self):
        image = self.archive.with_name("Moon Rabbit.dmg")
        self.package(image)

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
        self.command("ditto", "-x", "-k", source_zip, source_folder)
        self.assert_packaged_contents(mount_point, mount_point / "Licenses and Notices", source_folder)

    def expect_rejected(self, message, *, existing=False, status=1):
        if existing:
            self.archive.write_bytes(b"existing archive")
        result = self.package(status=status, error=message)
        if existing:
            self.assertEqual(self.archive.read_bytes(), b"existing archive")
        else:
            self.assertFalse(self.archive.exists())
        return result

    def test_packaging_errors_leave_an_existing_archive_intact(self):
        self.source.write_text("// Uncommitted change\n", encoding="utf-8")
        self.expect_rejected("Package from the clean checkout", existing=True)

    def test_rejects_untracked_source_even_when_git_status_hides_it(self):
        git(self.root, "config", "status.showUntrackedFiles", "no")
        write_file(self.root / "Sources/Untracked.swift")
        self.expect_rejected("Package from the clean checkout")

    def stamp(self):
        self.command("bash", self.script.with_name("stamp-build-revision"), self.build_revision, env=self.environment)

    def test_restoring_the_engine_after_build_does_not_clear_a_dirty_stamp(self):
        original = self.source.read_bytes()
        self.source.write_text("// local change\n")
        self.stamp()
        self.source.write_bytes(original)
        self.expect_rejected("App build revision does not match", existing=True)
        self.assertEqual(self.build_revision.read_text().strip(), self.commit + "-dirty")

    def test_packaging_rejects_engine_files_excluded_by_export_attributes(self):
        attributes = self.root / ".git/info/attributes"
        for path in (self.source, self.engine / "LICENSE"):
            with self.subTest(file=path):
                fixture(attributes, f"{path.relative_to(self.root)} export-ignore\n")
                self.expect_rejected("Exported Moon Prism files differ", existing=True)

    def test_packaging_preserves_staged_engine_changes_despite_a_clean_working_file(self):
        original = self.source.read_bytes()
        self.source.write_bytes(b"staged change")
        path = self.source.relative_to(self.root)
        git(self.root, "add", path)
        self.source.write_bytes(original)
        self.expect_rejected("Package from the clean checkout", existing=True)
        self.assertEqual(git(self.root, "show", f":{path}"), "staged change")
        self.assertEqual(self.source.read_bytes(), original)

    def test_packaging_requires_a_matching_clean_build_revision(self):
        self.build_revision.unlink()
        self.expect_rejected("App build revision is missing")
        for revision in ("a" * len(self.commit), self.commit + "-dirty", "unknown"):
            with self.subTest(revision=revision):
                self.build_revision.write_text(revision + "\n", encoding="utf-8")
                self.expect_rejected("App build revision does not match", existing=True)

    def test_rejects_a_bundle_without_an_executable(self):
        self.executable.chmod(0o644)
        self.expect_rejected("Expected a built Moon Rabbit.app")
