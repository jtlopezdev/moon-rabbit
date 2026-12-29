# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
import unittest

from git_fixture import git, git_fixture_environment


SCRIPTS = Path(__file__).resolve().parent


class PrepareSwiftTermTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        # Prepare one synthetic two-commit repository. Each test mutates its own copy.
        directory = TemporaryDirectory()
        cls.addClassCleanup(directory.cleanup)
        cls.template = Path(directory.name) / "Moon Rabbit"
        scripts = cls.template / "scripts"
        scripts.mkdir(parents=True)
        for name in ("prepare-swiftterm", "swiftterm-integrity"):
            shutil.copyfile(SCRIPTS / name, scripts / name)

        origin = cls.template / ".build/SourcePackages/checkouts/SwiftTerm"
        (origin / "Sources").mkdir(parents=True)
        git(origin, "init", "-q", "--template=")
        (origin / "Package.swift").write_text("// Package\n")
        (origin / ".gitignore").write_text("Ignored.swift\n")

        def commit(title):
            (origin / "Sources/Input.swift").write_text(f"// {title}\n")
            git(origin, "add", ".")
            git(origin, "commit", "-qm", title)
            return git(origin, "rev-parse", "HEAD")

        cls.initial = commit("Initial")
        cls.next = commit("Next")
        pin = cls.template / "Config/SwiftTermRevision"
        pin.parent.mkdir()
        pin.write_text(cls.initial)
        subprocess.run(
            ["bash", "scripts/prepare-swiftterm"], cwd=cls.template, env=git_fixture_environment(),
            check=True, timeout=10,
        )

    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = shutil.copytree(self.template, Path(directory.name) / "Moon Rabbit", symlinks=True)
        self.environment = git_fixture_environment()
        self.pin = self.root / "Config/SwiftTermRevision"
        self.origin = self.root / ".build/SourcePackages/checkouts/SwiftTerm"
        self.cache = self.root / ".build/Dependencies/SwiftTerm"
        self.marker = self.cache / ".moon-rabbit-pin"
        self.source = self.cache / "Sources/Input.swift"
        self.package = self.cache / "Package.swift"
        # The template was cloned from an absolute path. Keep even remote reads local to this case.
        git(self.cache, "remote", "set-url", "origin", str(self.origin))
        self.assertEqual(self.marker.read_text(), self.initial)
        self.assertEqual(git(self.cache, "rev-parse", "HEAD"), self.initial)

    def prepare(self):
        return subprocess.run(
            ["bash", "scripts/prepare-swiftterm"], cwd=self.root, env=self.environment,
            capture_output=True, text=True, timeout=10,
        )

    def assert_prepared(self):
        result = self.prepare()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(git(self.cache, "rev-parse", "HEAD"), self.pin.read_text())
        self.assertEqual(self.marker.read_text(), self.pin.read_text())

    def snapshot(self):
        files = {
            path.relative_to(self.cache): path.read_bytes()
            for path in self.cache.rglob("*") if ".git" not in path.parts and path.is_file()
        }
        return files, git(self.cache, "ls-files", "--stage"), git(self.cache, "rev-parse", "HEAD")

    def assert_preserved(self):
        before = self.snapshot()
        result = self.prepare()
        self.assertEqual(self.snapshot(), before)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("SwiftTerm", result.stderr)
        self.assertIn("move", result.stderr.lower())

    def edit_checkout(self):
        self.package.write_text("// staged\n")
        git(self.cache, "add", "Package.swift")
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
        git(
            upstream, "config", "--file", str(config), f"url.{upstream.as_uri()}.insteadOf",
            "https://github.com/jtlopezdev/SwiftTerm.git",
        )
        environment = self.environment | {"CI_PRIMARY_REPOSITORY_PATH": str(self.root), "GIT_CONFIG_GLOBAL": str(config)}
        subprocess.run([hook], cwd=self.root.parent, env=environment, check=True, capture_output=True, timeout=10)
        self.assertEqual(git(self.cache, "rev-parse", "HEAD"), self.initial)
        self.assertEqual(self.source.read_text(), "// Initial\n")
        self.edit_checkout()
        before = self.snapshot()
        result = subprocess.run([hook], cwd=self.root.parent, env=environment, capture_output=True, timeout=10)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.snapshot(), before)

    def test_local_edits_survive_matching_missing_and_changing_pins(self):
        self.edit_checkout()
        for marker, pin in ((self.initial, self.initial), (None, self.initial), (self.initial, self.next)):
            with self.subTest(marker=marker, pin=pin):
                if marker is None:
                    self.marker.unlink()
                else:
                    self.marker.write_text(marker)
                self.pin.write_text(pin)
                self.assert_preserved()

    def test_staged_edit_survives_even_if_working_file_matches_head(self):
        original = self.source.read_bytes()
        self.source.write_text("// staged\n")
        git(self.cache, "add", "Sources/Input.swift")
        self.source.write_bytes(original)
        self.assert_preserved()

    def test_untracked_sources_are_protected_even_when_ignored(self):
        for name in ("Additional.swift", "Ignored.swift"):
            with self.subTest(name=name):
                extra = self.source.with_name(name)
                extra.write_text("// added\n")
                self.assert_preserved()
                extra.unlink()

    def test_only_a_missing_marker_on_the_pinned_commit_can_be_recovered(self):
        self.marker.unlink()
        self.assert_prepared()
        self.marker.write_text(self.next)
        self.assert_preserved()
        self.marker.write_text(self.initial)
        git(self.cache, "checkout", "-q", "--detach", self.next.strip())
        self.assert_preserved()

    def test_unknown_directory_is_never_treated_as_the_parent_checkout(self):
        git(self.root, "init", "-q")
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

    def test_failed_or_interrupted_install_restores_the_previous_checkout(self):
        before = self.snapshot()
        self.pin.write_text(self.next)
        for failure in ("exit 1", 'kill -TERM "$PPID"; exit 143'):
            with self.subTest(failure=failure):
                injection = f'echo "intercepted checkout install" >&2; {failure}'
                self.intercept("mv", f'if [[ "$1" == */swiftterm.*/SwiftTerm ]]; then {injection}; fi')
                result = self.prepare()
                self.assertIn("intercepted checkout install", result.stderr)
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
                git(self.cache, "update-index", flag, "Sources/Input.swift")
                self.assert_preserved()
                git(self.cache, "update-index", flag.replace("--", "--no-"), "Sources/Input.swift")

    def test_clean_pin_change_keeps_stashed_work_in_the_previous_checkout(self):
        self.package.write_text("// stashed\n")
        git(self.cache, "stash", "push", "-q")
        self.pin.write_text(self.next)
        result = self.prepare()
        self.assertEqual(result.returncode, 0, result.stderr)
        previous, = self.cache.parent.glob("swiftterm.*/previous")
        self.assertIn(str(previous), result.stderr)
        self.assertEqual(git(previous, "show", "stash:Package.swift"), "// stashed\n")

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
        git(self.cache, "worktree", "add", "-q", "--detach", str(linked))
        (linked / "Package.swift").write_text("// local work\n")
        self.assert_prepared()
        self.pin.write_text(self.next)
        result = self.prepare()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("worktree", result.stderr)
        self.assertEqual(git(linked, "status", "--porcelain"), " M Package.swift\n")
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
        git(self.cache, "replace", self.initial.strip(), self.next.strip())
        git(self.cache, "restore", "--staged", "--worktree", "--source=HEAD", ".")
        self.assertEqual(self.source.read_text(), "// Next\n")
        self.assert_preserved()

    def test_case_only_renames_are_preserved(self):
        self.source.rename(self.source.with_name("Input.SWIFT"))
        self.assert_preserved()

    def test_clean_pin_change_is_reusable_even_after_finder_writes_metadata(self):
        self.pin.write_text(self.next)
        self.assert_prepared()
        prior = self.source.stat().st_ino
        self.assert_prepared()
        self.assertEqual(self.source.stat().st_ino, prior)
        self.assertEqual(self.source.read_text(), "// Next\n")
        (self.cache / ".DS_Store").write_bytes(b"finder")
        self.source.with_name(".DS_Store").write_bytes(b"finder")
        self.assert_prepared()
        self.assertEqual(self.source.stat().st_ino, prior)
