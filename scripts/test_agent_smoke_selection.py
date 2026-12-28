# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch


SELECTOR = Path(__file__).resolve().with_name("select-agent-smoke")


class AgentSmokeSelectionTests(unittest.TestCase):
    def selection(self, changed, event="pull_request"):
        with TemporaryDirectory() as temporary:
            directory = Path(temporary)
            environment = {
                "PATH": os.environ.get("PATH", os.defpath),
                "GIT_CONFIG_GLOBAL": os.devnull,
                "GIT_CONFIG_NOSYSTEM": "1",
            }

            def git(*args):
                subprocess.run(
                    ["git", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.com", *args],
                    cwd=directory, env=environment, capture_output=True, check=True,
                )

            git("init", "-q", "--template=")
            git("commit", "--allow-empty", "-qm", "Base")
            fixture = directory / changed
            fixture.parent.mkdir(parents=True, exist_ok=True)
            fixture.touch()
            git("add", ".")
            git("commit", "-qm", "Change")
            return subprocess.check_output(
                ["bash", SELECTOR, event], cwd=directory, env=environment, text=True,
            )

    def test_agent_smokes_cover_production_paths_and_fixtures(self):
        for changed in (
            "Sources/TerminalMenus.swift",
            "Sources/Policy/TerminalFileDrop.swift",
            "Sources/Prism/PrismTerminalView.swift",
            "Sources/PTY/TerminalSpawn.c",
            "Packages/MoonPrism/Package.swift",
            "Packages/MoonPrism/Sources/MoonPrism/LiveSession.swift",
            "Sources/TerminalFilePromises.swift",
            "Resources/ShellIntegration/zsh/.zshenv",
            "Config/SwiftTermRevision",
            "Config/MoonRabbit-Info.plist",
            "Makefile",
            "Tests/Support/FileDropFixture.swift",
            "Tests/Policy/ProgramAttentionTests.swift",
            "Tests/Policy/AttentionPaneTests.swift",
            "Tests/AgentAttentionFindTests.swift",
            "Tests/Policy/TerminalTabIndicatorTests.swift",
            "scripts/check",
            "scripts/prepare-swiftterm",
            "scripts/swiftterm-integrity",
            "scripts/stamp-build-revision",
            "scripts/check_test_results.py",
            "scripts/test-agent",
            "scripts/select-agent-smoke",
            ".github/workflows/quality.yml",
        ):
            with self.subTest(changed=changed):
                self.assertEqual(self.selection(changed), "smoke=true\n")

    def test_main_debug_does_not_repeat_the_pr_smokes(self):
        self.assertEqual(self.selection("Sources/TerminalMenus.swift", "push"), "smoke=false\n")

    def test_documentation_only_pr_skips_smoke_and_manual_run_includes_it(self):
        self.assertEqual(self.selection("README.md"), "smoke=false\n")
        self.assertEqual(self.selection("README.md", "workflow_dispatch"), "smoke=true\n")

    def test_agent_specific_smoke_changes_select_the_agent_smokes(self):
        for changed in (
            "Tests/RealCodexAttentionTests.swift",
            "Tests/RealCodexProjectTests.swift",
            "Tests/TerminalNativePasteTests.swift",
            "Tests/TerminalPaneFocusMenuTests.swift",
            "scripts/mock-codex-responses.py",
            "scripts/fixtures/codex-project.zsh",
            "scripts/test_codex_project.py",
            "scripts/shared_evidence.py",
            "Tests/RealClaudeAttentionTests.swift",
            "scripts/mock-claude-responses.py",
            "Tests/RealOpenCodeAttentionTests.swift",
            "scripts/mock-opencode-responses.py",
        ):
            with self.subTest(changed=changed):
                self.assertEqual(self.selection(changed), "smoke=true\n")

    def test_fixture_repositories_ignore_git_signing_and_template_hooks(self):
        with TemporaryDirectory() as temporary:
            directory = Path(temporary)
            signing = directory / "gitconfig"
            signing.write_text(
                "[commit]\n    gpgsign = true\n"
                f"[gpg]\n    program = \"{directory / 'missing-signer'}\"\n",
                encoding="utf-8",
            )
            hooks = directory / "template/hooks"
            hooks.mkdir(parents=True)
            hook = hooks / "pre-commit"
            hook.write_text("#!/bin/sh\nexit 99\n", encoding="ascii")
            hook.chmod(0o700)
            for environment in (
                {"GIT_CONFIG_GLOBAL": str(signing), "GIT_TEMPLATE_DIR": ""},
                {"GIT_CONFIG_GLOBAL": os.devnull, "GIT_TEMPLATE_DIR": str(hooks.parent)},
            ):
                with self.subTest(environment=environment), patch.dict(os.environ, environment):
                    self.assertEqual(self.selection("Sources/TerminalMenus.swift"), "smoke=true\n")
