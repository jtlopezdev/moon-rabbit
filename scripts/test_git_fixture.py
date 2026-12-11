# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from git_fixture import git_fixture_environment


class GitFixtureTests(unittest.TestCase):
    def test_fixture_writes_stay_local_even_when_called_from_git(self):
        with TemporaryDirectory() as temporary:
            root = Path(temporary)
            checkout = root / "checkout"
            checkout.mkdir()
            template = root / "template"
            template.mkdir()
            (template / "from-template").touch()
            caller = {
                "GIT_DIR": str(root / "other-repository"),
                "GIT_WORK_TREE": str(checkout),
                "GIT_INDEX_FILE": str(root / "other-index"),
                "GIT_TEMPLATE_DIR": str(template),
            }
            with patch.dict(os.environ, caller):
                environment = git_fixture_environment()

            (checkout / "fixture").touch()
            for args in (["init", "-q"], ["add", "fixture"]):
                subprocess.run(["git", *args], cwd=checkout, env=environment, check=True, timeout=10)
            self.assertFalse((root / "other-repository").exists())
            self.assertFalse((root / "other-index").exists())
            self.assertTrue((checkout / ".git/index").is_file())
            self.assertFalse((checkout / ".git/from-template").exists())
