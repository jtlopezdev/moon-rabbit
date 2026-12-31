# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Check runner selection and exercise the inline Bash gates without checkout access."""

from pathlib import Path
from tempfile import TemporaryDirectory
import textwrap

from script_fixture import ScriptCase, WORKFLOW, fixture, stub_tool


class CheckStepTests(ScriptCase):
    def stub_check(self):
        self.root = self.temporary()
        fixture(self.root / "scripts/check", 'echo "$*"\nexit "$CHECK_STATUS"\n')

    def check_step(self, step, expected, **env):
        for code in (0, 1):
            with self.subTest(step=step, code=code, **env):
                result = self.run_step(step, status=code, cwd=self.root, RUNNER_TEMP=str(self.root),
                                       CHECK_STATUS=str(code), **env)
                self.assertEqual(result.stdout.strip(), expected, result.stderr)


class RunnerSelectionTests(CheckStepTests):
    def test_moon_prism_inherits_the_xcode_pin_only_on_mac(self):
        root = self.temporary()
        for name in ("swift", "make"):
            stub_tool(root / name, 'echo "$* ${DEVELOPER_DIR-unset}"')
        for runner, expected in (("Linux", "unset"), ("macOS", "/pinned/Xcode")):
            with self.subTest(runner=runner):
                result = self.run_step("Build and test the isolated package in Debug and Release",
                                       PATH=str(root), RUNNER_OS=runner, DEVELOPER_DIR="/pinned/Xcode")
                self.assertEqual(result.stdout.splitlines(), [f"--version {expected}", f"test-moon-prism {expected}"])

    def test_latency_defaults_to_github_and_only_accepts_the_getmac_label(self):
        # GitHub evaluates runs-on before any step runs. Pin the allowed expression directly.
        workflow = WORKFLOW.with_name("typing-latency.yml").read_text()
        self.assertEqual(
            [line.strip() for line in workflow.splitlines() if line.lstrip().startswith("runs-on:")],
            ["runs-on: ${{ vars.TYPING_LATENCY_RUNNER == 'getmac-tahoe' && "
             "(github.event_name != 'pull_request' || github.event.pull_request.head.repo.full_name == github.repository) "
             "&& 'getmac-tahoe' || 'macos-26' }}"],
        )

    def test_getmac_requires_a_recorded_first_attempt_on_main_or_a_same_repo_pr(self):
        workflow = WORKFLOW.read_text()
        prepare, jobs = workflow.split("\n  moon_prism:\n")
        self.assertIn("github.run_attempt == '1' && ((github.event_name == 'push' && github.ref == 'refs/heads/main') "
                      "|| (github.event_name == 'pull_request' && "
                      "github.event.pull_request.head.repo.full_name == github.repository && "
                      "!github.event.pull_request.draft))", " ".join(prepare.split()))
        self.assertIn("shared_desktop: ${{ steps.capacity.outputs.shared_desktop }}", prepare)
        self.assertIn("steps.reserve.outputs.artifact-id != ''", prepare)
        self.assertIn("if: steps.capacity.outputs.getmac == 'true'", prepare)
        self.assertNotIn("secrets.", prepare)
        condition = "needs.prepare.outputs.getmac == 'true' && github.run_attempt == '1'"
        selectors = [line.strip() for line in jobs.splitlines() if "runs-on:" in line and "getmac" in line]
        self.assertCountEqual(selectors, [
            "runs-on: ${{ " + condition + " && matrix.os == 'macos-26' && 'getmac-tahoe' || matrix.os }}",
            "runs-on: ${{ " + condition + " && 'getmac-sequoia' || 'macos-15' }}",
            "runs-on: ${{ " + condition + " && 'getmac-tahoe' || 'macos-26' }}",
        ])
        self.assertIn("getmac: ${{ " + condition + " }}", jobs)
        mutation = WORKFLOW.with_name("policy-mutation.yml").read_text()
        self.assertIn("github.event_name == 'pull_request' && "
                      "github.event.pull_request.head.repo.full_name == github.repository && "
                      "inputs.getmac && 'getmac-tahoe' || 'macos-26'", mutation)

    def test_accessibility_runs_every_planned_group(self):
        before, tests = WORKFLOW.read_text().split("\n  accessibility:\n")
        tests, after = tests.split("\n  release:\n")
        self.assertIn("fail-fast: false", tests)
        self.assertIn("runs-on: macos-26", tests)
        self.assertIn("bash scripts/check --accessibility-only", before)
        self.assertIn("fromJSON(needs.accessibility_build.outputs.plan).groups", tests)
        self.assertIn("TEST_PLAN: ${{ needs.accessibility_build.outputs.plan }}", tests)
        self.assertIn('--accessibility-group "$RUNNER_TEMP" "$TEST_GROUP"', tests)
        self.assertIn('arguments+=(--ci-debug)', before)
        self.assertNotIn("if: github.event_name != 'push'", before)
        self.assertIn("needs: [prepare, release]", after)

    def test_single_machine_ui_runs_all_tests_and_propagates_failures(self):
        self.stub_check()
        fixture(self.root / ".build/check.stub/accessibility-timings", "timings")
        self.check_step("Run all accessibility tests on the Debug Mac", "--accessibility-only",
                        GITHUB_STEP_SUMMARY=str(self.root / "summary"))

    def test_accessibility_uploads_are_limited_to_failure_diagnostics(self):
        jobs = WORKFLOW.read_text().split("\n  accessibility_build:\n")[1].split("\n  release:\n")[0]
        before, diagnostics = jobs.split("Save accessibility diagnostics")
        self.assertNotIn("download-artifact", jobs)
        self.assertNotIn("upload-artifact", before)
        self.assertIn("if: failure()", diagnostics)
        self.assertEqual(diagnostics.count("upload-artifact"), 1)
        paths = textwrap.dedent(diagnostics.split("path: |\n")[1]).strip().splitlines()
        self.assertEqual(paths, [
            ".build/check.*/Tests-Accessibility.xcresult/",
            ".build/check.*/accessibility-test-selection",
            "${{ runner.temp }}/accessibility.log",
        ])

    def test_other_workflows_do_not_depend_on_getmac(self):
        for name in ("signed-build.yml", "release-label.yml"):
            with self.subTest(workflow=name):
                workflow = WORKFLOW.with_name(name).read_text()
                self.assertNotIn("getmac", workflow.lower())
                self.assertNotIn("TYPING_LATENCY_RUNNER", workflow)


class MutationWorkflowTests(ScriptCase):
    def test_only_a_verified_toolchain_reaches_the_mutation_step(self):
        for has_preferred, version, accepted in (
            (False, "Xcode 27.2\nBuild version 27B52", True),
            (False, "Xcode 27.2\nBuild version unknown", False),
            (True, "Xcode 26.6\nBuild version 17F113", True),
            (True, "Xcode 26.6\nBuild version unknown", False),
        ):
            with self.subTest(version=version), TemporaryDirectory() as directory:
                root = Path(directory)
                preferred = root / "Xcode 26.6"
                selected = root / "Xcode Default"
                toolchain = preferred if has_preferred else selected
                fixture(toolchain / "version", version)
                stub_tool(root / "xcode-select", 'echo "$SELECTED"')
                stub_tool(root / "xcodebuild", '/bin/cat "$DEVELOPER_DIR/version"')
                output = fixture(root / "env")
                result = self.run_step("Verify supported Xcode", status=0 if accepted else 1,
                                       workflow=WORKFLOW.with_name("policy-mutation.yml"), PATH=directory,
                                       PREFERRED_DEVELOPER_DIR=str(preferred), SELECTED=str(selected),
                                       GITHUB_ENV=str(output))
                self.assertEqual(output.read_text(), f"DEVELOPER_DIR={toolchain}\n" if accepted else "")
                if not accepted:
                    self.assertIn("::error::", result.stdout)


class QualityWorkflowTests(CheckStepTests):
    def test_split_checks_use_both_ci_phases_and_keep_full_preview(self):
        self.assertIn("  MOON_RABBIT_ALLOW_DESKTOP: '1'", WORKFLOW.read_text().split("jobs:")[0])
        self.stub_check()
        for step, preview, smoke, expected in (
            ("Run Debug checks or full preview checks", "false", "false", "--ci-debug"),
            ("Run Debug checks or full preview checks", "false", "true", "--ci-debug --retain-debug-build"),
            ("Run source and Release checks", "false", "false", "--ci-release"),
            ("Run Debug checks or full preview checks", "true", "true", "--full --retain-debug-build"),
        ):
            self.check_step(step, expected, PREVIEW_REQUESTED=preview, SMOKE_SELECTED=smoke)

    def test_shared_desktop_splits_the_release_build_and_optimized_tests(self):
        self.stub_check()
        self.check_step("Run source and Release checks", "--ci-release-app", SHARED_DESKTOP="true")
        self.check_step("Run optimized tests on the Debug Mac", "--ci-release-tests", SHARED_DESKTOP="true")

    def gate(self, expected, **changes):
        environment = {
            "GITHUB_EVENT_NAME": "push", "GITHUB_REF": "refs/heads/main",
            "PREVIEW_REQUESTED": "false", "DEBUG_RESULT": "success", "PRISM_RESULT": "success",
            "ACCESSIBILITY_BUILD_RESULT": "success", "ACCESSIBILITY_RESULT": "success",
            "RELEASE_RESULT": "success",
            "SEQUOIA_RESULT": "success", "POLICY_SELECTION_RESULT": "success",
            "POLICY_SELECTED": "", "POLICY_MUTATION_RESULT": "skipped",
        }
        result = self.run_step("Require the expected job results", status=expected, **(environment | changes))
        if expected:
            self.assertIn("::error::", result.stdout)

    def require_jobs(self, *keys, **event):
        for key in keys:
            for result in ("", "failure", "cancelled", "skipped"):
                with self.subTest(key=key, result=result, **event):
                    self.gate(1, **event, **{key: result})

    def test_push_requires_both_phases_and_sequoia(self):
        self.gate(0)
        self.require_jobs("PRISM_RESULT", "DEBUG_RESULT", "RELEASE_RESULT", "SEQUOIA_RESULT",
                          "ACCESSIBILITY_BUILD_RESULT", "ACCESSIBILITY_RESULT")
        self.gate(1, GITHUB_REF="refs/heads/topic")
        self.gate(1, PREVIEW_REQUESTED="true", RELEASE_RESULT="skipped", SEQUOIA_RESULT="skipped")

    def test_debug_must_publish_its_results_directory(self):
        for path, status in (("", 1), (str(WORKFLOW), 1), (str(WORKFLOW.parent), 0)):
            with self.subTest(path=path):
                self.run_step("Check test result handoff", status=status, CHECK_RESULTS=path, SMOKE_SELECTED="false")

    def test_pr_requires_parallel_debug_and_selected_mutations(self):
        pr = dict(GITHUB_EVENT_NAME="pull_request", GITHUB_REF="refs/pull/1/merge")
        self.gate(0, **pr, POLICY_SELECTED="false")
        self.gate(0, **pr, POLICY_SELECTED="true", POLICY_MUTATION_RESULT="success")
        self.gate(1, **pr, POLICY_SELECTED="true")
        self.gate(1, **pr, POLICY_SELECTED="")
        for key in ("DEBUG_RESULT", "RELEASE_RESULT", "SEQUOIA_RESULT", "POLICY_SELECTION_RESULT"):
            with self.subTest(key=key):
                self.gate(1, **(pr | {key: "skipped"}), POLICY_SELECTED="false")

    def test_shared_desktop_requires_successful_inline_audits_and_no_duplicate_matrix(self):
        push = dict(SHARED_DESKTOP="true", INLINE_AUDITS="success", INLINE_OPTIMIZED="success",
                    ACCESSIBILITY_BUILD_RESULT="skipped", ACCESSIBILITY_RESULT="skipped")
        pr = push | dict(GITHUB_EVENT_NAME="pull_request", GITHUB_REF="refs/pull/1/merge", POLICY_SELECTED="false")
        self.gate(0, **pr)
        for result in ("skipped", "failure", "cancelled", ""):
            self.gate(1, **(pr | dict(INLINE_AUDITS=result)))
            self.gate(1, **(pr | dict(INLINE_OPTIMIZED=result)))
        for key in ("ACCESSIBILITY_BUILD_RESULT", "ACCESSIBILITY_RESULT"):
            self.gate(1, **(pr | {key: "success"}))
        self.gate(0, **push)
        self.gate(1, **push, GITHUB_EVENT_NAME="workflow_dispatch")
        self.gate(1, **push, GITHUB_REF="refs/heads/topic")
        for key in ("INLINE_AUDITS", "INLINE_OPTIMIZED"):
            self.gate(1, **(push | {key: "skipped"}))

    def test_only_manual_main_preview_skips_release_and_sequoia(self):
        manual = dict(GITHUB_EVENT_NAME="workflow_dispatch")
        self.gate(0, **manual)
        preview = manual | dict(RELEASE_RESULT="skipped", SEQUOIA_RESULT="skipped",
                                ACCESSIBILITY_BUILD_RESULT="skipped", ACCESSIBILITY_RESULT="skipped")
        self.gate(1, **preview)
        self.gate(0, **preview, PREVIEW_REQUESTED="true")
        self.gate(1, **(preview | dict(PRISM_RESULT="skipped")), PREVIEW_REQUESTED="true")
        self.gate(1, **(preview | dict(ACCESSIBILITY_RESULT="failure")), PREVIEW_REQUESTED="true")
        self.gate(1, **preview, PREVIEW_REQUESTED="true", GITHUB_REF="refs/heads/topic")

    def test_standalone_accessibility_is_required_for_prs_and_regular_manual_runs(self):
        for event in ("pull_request", "workflow_dispatch"):
            self.require_jobs("ACCESSIBILITY_BUILD_RESULT", "ACCESSIBILITY_RESULT",
                              GITHUB_EVENT_NAME=event, POLICY_SELECTED="false")

    def test_accessibility_matrix_must_cover_every_assignment(self):
        for plan, status in (
            ('{"groups":[1,2],"assignments":[["a"],["b"]]}', 0),
            ("", 1), ("{}", 1), ('{"groups":[],"assignments":[]}', 1),
            ('{"groups":[1,2],"assignments":[["a"],[]]}', 1),
            ('{"groups":[1],"assignments":[["a"],["b"]]}', 1),
            ('{"groups":[1,1],"assignments":[["a"],["b"]]}', 1),
            ('{"groups":[1,3],"assignments":[["a"],["b"]]}', 1),
        ):
            with self.subTest(plan=plan):
                self.run_step("Check accessibility test plan", status=status, TEST_PLAN=plan)

    def test_artifact_handoff_requires_an_id_and_the_producing_attempt(self):
        archive = "moon-rabbit-sequoia-2.zip"
        for artifact, name, status in (
            ("123", archive, 0), ("", archive, 1), ("0", archive, 1), ("123,456", archive, 1),
            ("123", "", 1), ("123", "moon-rabbit-sequoia-1.zip", 1),
        ):
            with self.subTest(artifact=artifact, name=name):
                self.run_step("Check Sequoia artifact handoff", status=status, ARTIFACT_ID=artifact,
                              ARCHIVE=name, GITHUB_RUN_ATTEMPT="2")
