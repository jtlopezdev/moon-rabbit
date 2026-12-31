# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import os
import subprocess
from unittest.mock import patch

from git_fixture import git_fixture_environment
from script_fixture import ScriptCase, fixture


class GitFixtureTests(ScriptCase):
    def test_fixture_writes_stay_local_even_when_called_from_git(self):
        root = self.temporary()
        checkout = root / "checkout"
        template = root / "template"
        fixture(checkout / "fixture")
        fixture(template / "from-template")
        caller = {
            "GIT_DIR": str(root / "other-repository"),
            "GIT_WORK_TREE": str(checkout),
            "GIT_INDEX_FILE": str(root / "other-index"),
            "GIT_TEMPLATE_DIR": str(template),
        }
        with patch.dict(os.environ, caller):
            environment = git_fixture_environment()

        for args in (["init", "-q"], ["add", "fixture"]):
            subprocess.run(["git", *args], cwd=checkout, env=environment, check=True, timeout=10)
        self.assertFalse((root / "other-repository").exists())
        self.assertFalse((root / "other-index").exists())
        self.assertTrue((checkout / ".git/index").is_file())
        self.assertFalse((checkout / ".git/from-template").exists())
