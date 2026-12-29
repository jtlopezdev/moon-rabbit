# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import os
import subprocess


def git_fixture_environment():
    # Git hooks can export repository and index paths that override the fixture's working directory.
    return {
        "PATH": os.environ.get("PATH", os.defpath),
        "GIT_ALLOW_PROTOCOL": "file",
        "GIT_CONFIG_GLOBAL": os.devnull,
        "GIT_CONFIG_NOSYSTEM": "1",
    }


def git(directory, *args):
    return subprocess.check_output(
        ["git", "--no-optional-locks", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.test",
         "-c", "maintenance.auto=false", *args],
        cwd=directory, env=git_fixture_environment(), text=True, timeout=10,
    )


def commit_file(directory, path):
    """Give a selector that compares HEAD to its first parent exactly one new path."""
    file = directory / path
    file.parent.mkdir(parents=True, exist_ok=True)
    file.touch()
    git(directory, "add", path)
    git(directory, "commit", "-qm", "Change")
