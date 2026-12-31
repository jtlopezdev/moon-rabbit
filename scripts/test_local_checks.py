# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import json
from pathlib import Path
import shutil

from git_fixture import git, git_fixture_environment
from local_checks import AUDITS, desktop_tests
from script_fixture import ScriptCase, NONZERO, copy_scripts, stub_tool
from xcode_fixture import ui_enumeration


ROOT = Path(__file__).resolve().parents[1]
PICKER = "Sources/TerminalPanePickerCell.swift"
METHOD = "testSwitchPaneAccessibility"
IDENTIFIER = f"MoonRabbitUITests/TerminalAccessibilityAuditTests/{METHOD}()"


class DesktopPlanTests(ScriptCase):
    def test_only_explicit_ui_boundaries_select_desktop_work(self):
        self.assertEqual(desktop_tests({
            "README.md", "Makefile", "scripts/check", "Tests/TerminalWindowTests.swift",
            "Sources/Policy/TerminalTabRename.swift", "Sources/Prism/PrismWriter.swift",
            "Sources/PTY/TerminalProcess.swift", "Packages/MoonPrism/Sources/MoonPrism/Screen.swift",
            "Tests/TerminalHostedKeyboardTests.swift", "UITests/TerminalAccessibilityFixture.swift",
            "Sources/NewControl.swift", "docs/\n" + PICKER,
        }), {})

    def test_audit_files_and_controls_only_select_their_own_cases(self):
        audit = "UITests/TerminalTabRenameAuditTests.swift"
        source = "Sources/TerminalTabRename.swift"
        self.assertEqual(desktop_tests({audit, source, PICKER}), {
            "testRenameSheetReturnsToTheTerminalAfterEscapeAndReturn": [source, audit],
            "testRightClickRenamesOnlyTheClickedBackgroundTab": [source, audit],
            METHOD: [PICKER],
        })

    def test_each_mapping_names_an_existing_control_and_audit(self):
        for method, audit in AUDITS.items():
            self.assertIn(f"func {method}()", (ROOT / audit.fixture).read_text())
            self.assertTrue(audit.seconds is None or audit.seconds > 0)
            self.assertTrue(audit.controls)
            for source in audit.controls:
                self.assertTrue((ROOT / source).is_file(), source)


class LocalCheckTests(ScriptCase):
    def setUp(self):
        self.root = self.temporary().resolve()
        shutil.copyfile(ROOT / "Makefile", self.root / "Makefile")
        scripts = copy_scripts(self.root, "local_checks.py", "optimized_tests.py", "partition_accessibility.py",
                               "partition_tests.py", "accessibility_evidence.py")
        # Exercise the real phase dispatch without recursively running this suite or compiling Swift.
        check = (ROOT / "scripts/check").read_text()
        stub = 'check_sources() { echo sources; }\ncheck_host() { echo host; }\n'
        (scripts / "check").write_text(check.replace("\nphase=local", "\n" + stub + "phase=local"))
        (scripts / "check").chmod(0o755)
        for name in ("check-prism-linkage", "prepare-swiftterm", "check_moon_prism.py"):
            (scripts / name).touch()
        (scripts / "check_test_results.py").write_text(
            'import pathlib, sys\npathlib.Path("verified").write_bytes(pathlib.Path(sys.argv[-2]).read_bytes())\n'
        )
        self.log = self.root / "calls"
        self.log.touch()
        for name, script in (("xcodebuild", XCODEBUILD), ("swift", "exit 0"), ("plutil", "echo local.moonrabbit.debug")):
            stub_tool(self.root / name, "set -eu\n" + script)
        self.environment = git_fixture_environment()
        self.environment["PATH"] = f"{self.root}:{self.environment['PATH']}"
        self.environment["TMPDIR"] = str(self.root)
        self.source = self.root / PICKER
        self.source.parent.mkdir()
        self.source.touch()
        (self.root / ".gitignore").write_text(".build/\n")
        git(self.root, "init", "-q", "--template=")
        git(self.root, "add", ".")
        git(self.root, "commit", "-qm", "base")

    def invoke(self, *args, success=True, **variables):
        return self.command(*args, env=self.environment | variables, cwd=self.root,
                            status=0 if success else NONZERO).stdout

    def test_clean_and_documentation_only_skip_xcode_even_with_replay_enabled(self):
        for target in ("make", "scripts/check"):
            self.assertIn("Skipping Xcode", self.invoke(target, MOON_RABBIT_ALLOW_DESKTOP="1"))
            (self.root / "README.md").touch()
        self.assertEqual(self.log.read_text(), "")

    def test_default_builds_changed_app_but_never_enumerates_or_runs_tests(self):
        self.source.write_text("change")
        self.assertIn("without launching", self.invoke("make", "check"))
        self.assertEqual(self.log.read_text().splitlines(), ["-version", "build-for-testing", "build-for-testing"])

    def test_plan_handles_deleted_staged_untracked_ignored_and_committed_files(self):
        self.source.rename(self.source.with_name("TerminalTabBadge.swift"))
        git(self.root, "add", "-A")
        (self.root / "Sources/TerminalFilePicker.swift").touch()
        (self.root / ".gitignore").write_text("Sources/TerminalTabRename.swift\n")
        (self.root / "Sources/TerminalTabRename.swift").touch()
        plan = self.invoke("make", "desktop-plan")
        self.assertIn(METHOD, plan)
        self.assertIn("testTabWithNeedsInputBadge", plan)
        self.assertIn("testInsertFilePathsWithoutDragging", plan)
        self.assertNotIn("testRenameSheet", plan)
        git(self.root, "add", "-A")
        git(self.root, "commit", "-qm", "change")
        self.assertIn("No matching", self.invoke("make", "desktop-plan"))
        self.assertEqual(plan, self.invoke("make", "desktop-plan", MOON_RABBIT_BASE="HEAD^"))
        self.assertEqual(self.log.read_text(), "")

    def test_stale_or_invalid_request_stops_before_xcode(self):
        self.invoke("make", "test-desktop", f"TEST={METHOD}", success=False)
        self.source.write_text("change")
        self.invoke("make", "test-desktop", success=False)
        self.invoke("make", "test-desktop", TEST=METHOD, DISCOVERY=enumeration(IDENTIFIER), success=False)
        self.invoke("make", "test-desktop", "TEST=testTabWithNeedsInputBadge", success=False)
        self.invoke("make", "test-desktop", f"TEST={METHOD}", MOON_RABBIT_BASE="missing", success=False)
        self.assertEqual(self.log.read_text(), "")

    def test_one_requested_audit_runs_and_is_verified(self):
        self.source.write_text("change")
        (self.root / "Sources/TerminalTabBadge.swift").touch()
        self.invoke("make", "test-desktop", f"TEST={METHOD}", DISCOVERY=enumeration(IDENTIFIER))
        self.assertEqual(self.log.read_text().splitlines(),
                         ["-version", "build-for-testing", "enumerate", f"-only-testing:{IDENTIFIER}"])
        self.assertEqual((self.root / "verified").read_text(), IDENTIFIER + "\n")

    def test_missing_discovery_or_reverted_edit_never_falls_back_to_all(self):
        for discovery, revert in ((enumeration(), "no"), (enumeration(IDENTIFIER), "yes")):
            self.source.write_text("change")
            self.log.write_text("")
            self.invoke("scripts/check", "--desktop", METHOD, DISCOVERY=discovery, REVERT=revert, success=False)
            self.assertEqual(self.log.read_text().splitlines(), ["-version", "build-for-testing", "enumerate"])
            self.assertFalse((self.root / "verified").exists())

    def test_broad_commands_require_explicit_replay(self):
        for phase in ("--debug-only", "--debug-without-accessibility", "--ci-debug", "--ci-release",
                      "--ci-release-app", "--ci-release-tests", "--release-only", "--accessibility-only",
                      "--accessibility-build", "--full", "--retain-debug-build"):
            self.invoke("scripts/check", phase, success=False)
        self.invoke("scripts/check", "--accessibility-group", ".", "1", success=False)
        self.assertEqual(self.log.read_text(), "")


def enumeration(*tests):
    other = "MoonRabbitUITests/TerminalAccessibilityAuditTests/testTabWithNeedsInputBadge()"
    return json.dumps(ui_enumeration([*tests, other]))


XCODEBUILD = """
case "${!#}" in
    -version|build-for-testing) echo "${!#}" >> calls ;;
    test-without-building)
        for arg in "$@"; do
            if [[ "$arg" == -test-enumeration-output-path ]]; then
                echo enumerate >> calls
                echo "$DISCOVERY" > "$2"
                if [[ "${REVERT:-}" == yes ]]; then : > Sources/TerminalPanePickerCell.swift; fi
                exit 0
            fi
            if [[ "$arg" == -only-testing:* ]]; then echo "$arg" >> calls; fi
            shift
        done ;;
    *) exit 1 ;;
esac
"""
