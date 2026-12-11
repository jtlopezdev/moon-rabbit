# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
import unittest

from git_fixture import git_fixture_environment


STAMPER = Path(__file__).with_name("stamp-build-revision")


class StampBuildRevisionTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.environment = git_fixture_environment()
        self.directory = Path(directory.name)
        self.root = self.directory / "Source"
        self.stamper = self.root / "scripts" / STAMPER.name
        self.stamper.parent.mkdir(parents=True)
        shutil.copyfile(STAMPER, self.stamper)
        shutil.copyfile(STAMPER.with_name("swiftterm-integrity"), self.stamper.with_name("swiftterm-integrity"))
        self.output = self.directory / "Moon Rabbit.app/Contents/Resources/MoonRabbitBuildRevision.txt"

    def git(self, *args):
        return subprocess.check_output(
            ["git", "-C", self.root, *args], cwd=self.directory, env=self.environment, text=True, timeout=10,
        ).strip()

    def commit(self):
        self.git("add", ".")
        self.git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.test",
                 "commit", "--quiet", "--no-gpg-sign", "-m", "Fixture")
        return self.git("rev-parse", "HEAD")

    def stamp(self):
        subprocess.run(["/bin/bash", self.stamper, self.output], env=self.environment, check=True, timeout=10)
        return self.output.read_text(encoding="utf-8").rstrip("\n")

    def test_incremental_build_replaces_only_a_changed_stamp(self):
        self.git("init", "--quiet")
        first = self.commit()
        self.assertEqual(self.stamp(), first)
        os.utime(self.output, (0, 0))
        self.assertEqual(self.stamp(), first)
        self.assertEqual(self.output.stat().st_mtime, 0)

        self.git("config", "status.showUntrackedFiles", "no")
        untracked = self.root / "Source.swift"
        untracked.touch()
        self.assertEqual(self.stamp(), first + "-dirty")
        second = self.commit()
        self.assertNotEqual(second, first)
        self.assertEqual(self.stamp(), second)

        untracked.write_text("changed\n", encoding="utf-8")
        self.assertEqual(self.stamp(), second + "-dirty")
        self.git("restore", "Source.swift")
        self.assertEqual(self.stamp(), second)

    def test_source_archive_has_unknown_revision_even_inside_another_checkout(self):
        self.assertEqual(self.stamp(), "unknown")
        subprocess.run(
            ["git", "-C", self.directory, "init", "--quiet"], env=self.environment, check=True, timeout=10,
        )
        self.assertEqual(self.stamp(), "unknown")

    def test_checkout_without_a_commit_has_unknown_revision(self):
        self.git("init", "--quiet")
        self.assertEqual(self.stamp(), "unknown")
