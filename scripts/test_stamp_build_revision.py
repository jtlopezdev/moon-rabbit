# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import os

from git_fixture import git, git_fixture_environment
from script_fixture import ScriptCase, copy_scripts


class StampBuildRevisionTests(ScriptCase):
    def setUp(self):
        self.directory = self.temporary()
        self.environment = git_fixture_environment()
        self.root = self.directory / "Source"
        scripts = copy_scripts(self.root, "stamp-build-revision", "swiftterm-integrity")
        self.stamper = scripts / "stamp-build-revision"
        self.output = self.directory / "Moon Rabbit.app/Contents/Resources/MoonRabbitBuildRevision.txt"

    def git(self, *args):
        return git(self.root, *args).strip()

    def commit(self):
        self.git("add", ".")
        self.git("commit", "--quiet", "--no-gpg-sign", "-m", "Fixture")
        return self.git("rev-parse", "HEAD")

    def stamp(self):
        self.command("/bin/bash", self.stamper, self.output, env=self.environment)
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
        git(self.directory, "init", "--quiet")
        self.assertEqual(self.stamp(), "unknown")

    def test_checkout_without_a_commit_has_unknown_revision(self):
        self.git("init", "--quiet")
        self.assertEqual(self.stamp(), "unknown")
