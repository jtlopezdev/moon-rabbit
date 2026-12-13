# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
import unittest

from git_fixture import git_fixture_environment


SCRIPTS = Path(__file__).resolve().parent


class PrepareSwiftTermTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name) / "Moon Rabbit"
        self.environment = git_fixture_environment()
        scripts = self.root / "scripts"
        scripts.mkdir(parents=True)
        for name in ("prepare-swiftterm", "swiftterm-integrity"):
            shutil.copyfile(SCRIPTS / name, scripts / name)

        self.pin = self.root / "Config/SwiftTermRevision"
        self.pin.parent.mkdir()
        self.origin = self.root / ".build/SourcePackages/checkouts/SwiftTerm"
        self.cache = self.root / ".build/Dependencies/SwiftTerm"
        self.marker = self.cache / ".moon-rabbit-pin"
        self.source = self.cache / "Sources/Input.swift"
        self.package = self.cache / "Package.swift"
        (self.origin / "Sources").mkdir(parents=True)
        self.git(self.origin, "init", "-q")
        (self.origin / "Package.swift").write_text("// Package\n")
        (self.origin / ".gitignore").write_text("Ignored.swift\n")
        self.initial = self.commit("Initial")
        self.next = self.commit("Next")
        self.pin.write_text(self.initial)
        self.assert_prepared()

    def git(self, where, *args):
        return subprocess.check_output(
            ["git", "--no-optional-locks", "-c", "user.name=Fixture",
             "-c", "user.email=fixture@example.test", *args],
            cwd=where, env=self.environment, text=True, timeout=10,
        )

    def commit(self, title):
        (self.origin / "Sources/Input.swift").write_text(f"// {title}\n")
        self.git(self.origin, "add", ".")
        self.git(self.origin, "commit", "-qm", title)
        return self.git(self.origin, "rev-parse", "HEAD")

    def prepare(self):
        return subprocess.run(
            ["bash", "scripts/prepare-swiftterm"], cwd=self.root, env=self.environment,
            capture_output=True, text=True, timeout=10,
        )

    def assert_prepared(self):
        result = self.prepare()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.git(self.cache, "rev-parse", "HEAD"), self.pin.read_text())
        self.assertEqual(self.marker.read_text(), self.pin.read_text())

    def snapshot(self):
        files = {
            path.relative_to(self.cache): path.read_bytes()
            for path in self.cache.rglob("*") if ".git" not in path.parts and path.is_file()
        }
        return files, self.git(self.cache, "ls-files", "--stage"), self.git(self.cache, "rev-parse", "HEAD")

    def assert_preserved(self):
        before = self.snapshot()
        result = self.prepare()
        self.assertEqual(self.snapshot(), before)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("SwiftTerm", result.stderr)
        self.assertIn("move", result.stderr.lower())

    def edit_checkout(self):
        self.package.write_text("// staged\n")
        self.git(self.cache, "add", "Package.swift")
        self.source.write_text("// unstaged\n")
        self.source.with_name("Additional.swift").write_text("// local\n")

    def test_xcode_cloud_fetches_the_pin_without_a_cache_and_propagates_failures(self):
        hook = SCRIPTS.parent / "ci_scripts/ci_post_clone.sh"
        # Route the real fetch to a file-only origin outside the clean checkout.
        build = self.root / ".build"
        upstream = self.root.parent / "upstream"
        self.origin.rename(upstream)
        build.rename(self.root.parent / "previous build")
        config = self.root.parent / "gitconfig"
        self.git(upstream, "config", "--file", str(config), f"url.{upstream.as_uri()}.insteadOf",
                 "https://github.com/jtlopezdev/SwiftTerm.git")
        environment = self.environment | {"CI_PRIMARY_REPOSITORY_PATH": str(self.root), "GIT_CONFIG_GLOBAL": str(config)}
        subprocess.run([hook], cwd=self.root.parent, env=environment, check=True, capture_output=True, timeout=10)
        self.assertEqual(self.git(self.cache, "rev-parse", "HEAD"), self.initial)
        self.assertEqual(self.source.read_text(), "// Initial\n")
        self.edit_checkout()
        before = self.snapshot()
        result = subprocess.run([hook], cwd=self.root.parent, env=environment, capture_output=True, timeout=10)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.snapshot(), before)

    def test_matching_marker_does_not_hide_edits(self):
        self.edit_checkout()
        self.assert_preserved()

    def test_missing_marker_does_not_discard_edits(self):
        self.edit_checkout()
        self.marker.unlink()
        self.assert_preserved()

    def test_pin_change_does_not_discard_edits(self):
        self.edit_checkout()
        self.pin.write_text(self.next)
        self.assert_preserved()

    def test_staged_edit_survives_even_if_working_file_matches_head(self):
        original = self.source.read_bytes()
        self.source.write_text("// staged\n")
        self.git(self.cache, "add", "Sources/Input.swift")
        self.source.write_bytes(original)
        self.assert_preserved()

    def test_untracked_sources_are_protected_even_when_ignored(self):
        for name in ("Additional.swift", "Ignored.swift"):
            with self.subTest(name=name):
                extra = self.source.with_name(name)
                extra.write_text("// added\n")
                self.assert_preserved()
                extra.unlink()

    def test_a_clean_different_head_is_not_reused_or_discarded(self):
        self.git(self.cache, "checkout", "-q", "--detach", self.next.strip())
        self.assert_preserved()

    def test_missing_marker_can_be_recovered_from_a_clean_pinned_head(self):
        self.marker.unlink()
        self.assert_prepared()

    def test_a_stale_marker_cannot_authorize_replacing_a_different_commit(self):
        self.marker.write_text(self.next)
        self.assert_preserved()

    def test_unknown_directory_is_never_treated_as_the_parent_checkout(self):
        self.git(self.root, "init", "-q")
        (self.root / ".gitignore").write_text("/.build/\n")
        (self.cache / ".git").rename(self.root / "detached-git")
        result = self.prepare()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("move", result.stderr.lower())
        self.assertEqual(self.source.read_text(), "// Initial\n")

    def intercept(self, command, script):
        binary = self.root / command
        original = shutil.which(command)
        binary.write_text(f'#!/bin/bash\n{script}\nexec "{original}" "$@"\n')
        binary.chmod(0o755)
        self.environment["PATH"] = os.pathsep.join((str(self.root), self.environment["PATH"]))

    def test_an_edit_during_clone_is_preserved(self):
        self.pin.write_text(self.next)
        self.intercept("git", 'if [[ "$1" == clone ]]; then echo edit > .build/Dependencies/SwiftTerm/Package.swift; fi')
        result = self.prepare()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("move", result.stderr.lower())
        self.assertEqual(self.package.read_text(), "edit\n")
        self.assertEqual(self.marker.read_text(), self.initial)

    def test_failed_install_restores_the_previous_checkout(self):
        before = self.snapshot()
        self.pin.write_text(self.next)
        self.intercept("mv", 'if [[ "$1" == */swiftterm.*/SwiftTerm ]]; then exit 1; fi')
        result = self.prepare()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.snapshot(), before)

    def test_interrupt_during_install_restores_the_previous_checkout(self):
        before = self.snapshot()
        self.pin.write_text(self.next)
        self.intercept("mv", 'if [[ "$1" == */swiftterm.*/SwiftTerm ]]; then kill -TERM "$PPID"; exit 143; fi')
        result = self.prepare()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.snapshot(), before)

    def test_invalid_pin_is_rejected_before_fetch(self):
        self.pin.write_text("not-a-commit")
        before = self.snapshot()
        result = self.prepare()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Config/SwiftTermRevision", result.stderr)
        self.assertEqual(self.snapshot(), before)

    def test_git_flags_that_hide_worktree_edits_are_rejected(self):
        self.source.write_text("// local\n")
        for flag in ("--assume-unchanged", "--skip-worktree"):
            with self.subTest(flag=flag):
                self.git(self.cache, "update-index", flag, "Sources/Input.swift")
                self.assert_preserved()
                self.git(self.cache, "update-index", flag.replace("--", "--no-"), "Sources/Input.swift")

    def test_clean_pin_change_keeps_stashed_work_in_the_previous_checkout(self):
        self.package.write_text("// stashed\n")
        self.git(self.cache, "stash", "push", "-q")
        self.pin.write_text(self.next)
        result = self.prepare()
        self.assertEqual(result.returncode, 0, result.stderr)
        previous, = self.cache.parent.glob("swiftterm.*/previous")
        self.assertIn(str(previous), result.stderr)
        self.assertEqual(self.git(previous, "show", "stash:Package.swift"), "// stashed\n")

    def test_finder_metadata_does_not_invalidate_a_checkout(self):
        (self.cache / ".DS_Store").write_bytes(b"finder")
        self.source.with_name(".DS_Store").write_bytes(b"finder")
        self.assert_prepared()

    def test_pin_change_while_cloning_does_not_install_a_stale_revision(self):
        before = self.snapshot()
        self.pin.write_text(self.next)
        self.intercept("git", f'if [[ "$1" == clone ]]; then echo {self.initial.strip()} > Config/SwiftTermRevision; fi')
        self.intercept("mv", 'touch attempted-install')
        result = self.prepare()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("SwiftTermRevision", result.stderr)
        self.assertFalse((self.root / "attempted-install").exists())
        self.assertEqual(self.snapshot(), before)

    def test_pin_change_preserves_linked_worktrees(self):
        linked = self.root / "sibling"
        self.git(self.cache, "worktree", "add", "-q", "--detach", str(linked))
        (linked / "Package.swift").write_text("// local work\n")
        self.assert_prepared()
        self.pin.write_text(self.next)
        result = self.prepare()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("worktree", result.stderr)
        self.assertEqual(self.git(linked, "status", "--porcelain"), " M Package.swift\n")
        self.assertEqual(self.marker.read_text(), self.initial)

    def test_preparation_does_not_change_the_callers_git_repository(self):
        self.pin.write_text(self.next)
        original_head = (self.origin / ".git/HEAD").read_bytes()
        self.environment["GIT_DIR"] = str(self.origin / ".git")
        result = self.prepare()
        self.assertEqual((self.origin / ".git/HEAD").read_bytes(), original_head)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.marker.read_text(), self.next)

    def test_replacement_objects_cannot_substitute_unpinned_source(self):
        self.git(self.cache, "replace", self.initial.strip(), self.next.strip())
        self.git(self.cache, "restore", "--staged", "--worktree", "--source=HEAD", ".")
        self.assertEqual(self.source.read_text(), "// Next\n")
        self.assert_preserved()

    def test_case_only_renames_are_preserved(self):
        self.source.rename(self.source.with_name("Input.SWIFT"))
        self.assert_preserved()

    def test_clean_pin_change_and_repeat_preparation(self):
        self.pin.write_text(self.next)
        self.assert_prepared()
        prior = self.source.stat().st_ino
        self.assert_prepared()
        self.assertEqual(self.source.stat().st_ino, prior)
        self.assertEqual(self.source.read_text(), "// Next\n")
