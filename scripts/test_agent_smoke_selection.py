# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from git_fixture import commit_file, git, git_fixture_environment


SELECTOR = Path(__file__).resolve().with_name("select-agent-smoke")


class AgentSmokeSelectionTests(unittest.TestCase):
    def repository(self):
        temporary = TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        git(root, "init", "-q", "--template=")
        git(root, "commit", "--allow-empty", "-qm", "Base")
        return root

    def selection(self, root, event="pull_request"):
        return subprocess.check_output(
            ["bash", SELECTOR, event], cwd=root, env=git_fixture_environment(), text=True, timeout=10,
        )

    def test_agent_smokes_cover_production_paths_and_fixtures(self):
        root = self.repository()
        for changed in (
            "Sources/TerminalMenus.swift",
            "Sources/Policy/TerminalFileDrop.swift",
            "Sources/Prism/PrismTerminalView.swift",
            "Sources/PTY/TerminalSpawn.c",
            "Packages/MoonPrism/Package.swift",
            "Packages/MoonPrism/Sources/MoonPrism/LiveSession.swift",
            "Sources/TerminalFilePromises.swift",
            "Resources/ShellIntegration/zsh/.zshenv",
            "MoonRabbit.xcodeproj/project.pbxproj",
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
            "Tests/RealCodexAttentionTests.swift",
            "Tests/RealCodexProjectTests.swift",
            "Tests/TerminalNativePasteTests.swift",
            "Tests/TerminalPaneFocusMenuTests.swift",
            "Tests/ProgramTabBadgeTests.swift",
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
                commit_file(root, changed)
                self.assertEqual(self.selection(root), "smoke=true\n")

    def test_event_and_latest_diff_determine_whether_to_repeat_smokes(self):
        root = self.repository()
        commit_file(root, "Sources/TerminalMenus.swift")
        self.assertEqual(self.selection(root, "push"), "smoke=false\n")
        commit_file(root, "README.md")
        self.assertEqual(self.selection(root), "smoke=false\n")
        self.assertEqual(self.selection(root, "workflow_dispatch"), "smoke=true\n")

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
                    root = self.repository()
                    commit_file(root, "Sources/TerminalMenus.swift")
                    self.assertEqual(self.selection(root), "smoke=true\n")
