# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

from contextlib import redirect_stderr, redirect_stdout
from io import StringIO
import subprocess
from unittest.mock import patch

from check_release_startup import (
    SHELL_SOURCE, STARTUP_CONFIRMED, STARTUP_ISOLATED,
    compile_fixture, exercise_startup, main,
)
from script_fixture import ScriptCase, fixture


class ReleaseStartupTests(ScriptCase):
    def rejected_cli(self, *apps):
        with (
            patch("sys.argv", ["startup", *apps]),
            patch("check_release_startup.check_app") as check,
            redirect_stderr(StringIO()) as error,
            self.assertRaises(SystemExit) as failure,
        ):
            main()
        check.assert_not_called()
        return failure.exception.code, error.getvalue()

    def test_desktop_opt_in_is_required_before_launch(self):
        with patch.dict("os.environ", {"MOON_RABBIT_ALLOW_DESKTOP": ""}):
            _, error = self.rejected_cli("Moon Rabbit.app")
            self.assertIn("MOON_RABBIT_ALLOW_DESKTOP", error)

    def test_only_one_app_can_be_checked(self):
        code, _ = self.rejected_cli("First.app", "Second.app")
        self.assertEqual(code, 2)

    def run_fixture(self, output="", returncode=0):
        root = self.temporary().resolve()
        process = subprocess.CompletedProcess([], returncode, stdout=output)
        with redirect_stdout(StringIO()), patch("subprocess.run", return_value=process) as run:
            exercise_startup(root / "app-fixture", root / "fixture.dylib", root / "fixture-shell", root)
        return run.call_args

    def test_release_uses_the_packaged_executable_in_an_isolated_home(self):
        app = self.temporary().resolve() / "Moon Rabbit.app"
        executable = fixture(app / "Contents/MacOS/Moon Rabbit")
        output = f"{STARTUP_CONFIRMED}\n{STARTUP_ISOLATED}\n"
        with (
            patch("sys.argv", ["startup", str(app)]),
            patch.dict("os.environ", {"MOON_RABBIT_ALLOW_DESKTOP": "1"}),
            patch("check_release_startup.compile_fixture"),
            patch("subprocess.run", return_value=subprocess.CompletedProcess([], 0, stdout=output)) as run,
            redirect_stdout(StringIO()),
        ):
            main()
        run.assert_called_once()
        command = run.call_args.args[0]
        directory = run.call_args.kwargs["cwd"]
        self.assertEqual(command[-2], executable)
        self.assertEqual(run.call_args.kwargs["env"]["HOME"], str(directory))
        self.assertEqual(command[2], directory / "startup.sb")
        self.assertEqual(command[3], directory / "fixture-shell")

    def test_launch_passes_an_isolated_home_and_requires_probe_confirmation(self):
        call = self.run_fixture(f"{STARTUP_CONFIRMED}\n{STARTUP_ISOLATED}\n")
        command, = call.args
        directory = call.kwargs["cwd"]
        environment = call.kwargs["env"]
        self.assertEqual(command, [
            "/usr/bin/sandbox-exec", "-f", directory / "startup.sb",
            directory / "fixture-shell", "--launch", directory / "app-fixture",
            str(directory / "fixture.dylib"),
        ])
        self.assertEqual(environment["HOME"], str(directory))
        self.assertEqual(environment["CFFIXED_USER_HOME"], str(directory))
        self.assertEqual(environment["MOON_RABBIT_STARTUP_SHELL"], str(directory / "fixture-shell"))
        self.assertEqual(environment["MOON_RABBIT_ACCESSIBILITY_SCRIPT"], ":")
        self.assertNotIn("MOON_RABBIT_TEST_HOST", environment)
        self.assertNotIn("DYLD_INSERT_LIBRARIES", environment)

    def test_a_clean_exit_requires_both_the_current_probe_and_preferences_isolation(self):
        missing = "startup probe did not confirm"
        for output, error in (
            ("", missing),
            (f"Release startup confirmed the app menu and terminal window.\n{STARTUP_ISOLATED}\n", missing),
            (f"Release startup confirmed the app menu and Moon Prism terminal window.\n{STARTUP_ISOLATED}\n", missing),
            (f"{STARTUP_CONFIRMED}\n", "workspace preferences stayed in memory"),
        ):
            with self.subTest(output=output), self.assertRaisesRegex(RuntimeError, error):
                self.run_fixture(output)

    def test_a_confirmation_followed_by_failure_fails(self):
        with self.assertRaises(subprocess.CalledProcessError):
            self.run_fixture(f"{STARTUP_CONFIRMED}\n", returncode=1)

    def test_missing_probe_cannot_run_an_unlisted_shell_or_change_host_preferences(self):
        directory = self.temporary().resolve()
        scratch = directory / "scratch"
        scratch.mkdir()
        shell = scratch / "fixture-shell"
        compile_fixture(SHELL_SOURCE, shell)
        app_source = fixture(directory / "app-fixture.c", ISOLATION_ATTEMPT.encode("ascii"))
        executable = directory / "app-fixture"
        compile_fixture(app_source, executable)
        preferences = fixture(directory / "host-preferences.plist", b"original")
        original_mtime = preferences.stat().st_mtime_ns
        with (
            redirect_stdout(StringIO()) as output,
            self.assertRaisesRegex(RuntimeError, "startup probe did not confirm"),
        ):
            exercise_startup(executable, None, shell, scratch)
        self.assertIn("The unlisted shell and preference effects were denied.", output.getvalue())
        self.assertFalse((scratch / "unlisted-shell-ran").exists())
        self.assertEqual(preferences.read_bytes(), b"original")
        self.assertEqual(preferences.stat().st_mtime_ns, original_mtime)


ISOLATION_ATTEMPT = r"""
#include <errno.h>
#include <fcntl.h>
#include <mach/mach_init.h>
#include <servers/bootstrap.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/wait.h>
#include <unistd.h>

int main(void) {
    if (getenv("DYLD_INSERT_LIBRARIES") != NULL) { return 1; }

    pid_t child = fork();
    if (child == -1) { return 2; }
    if (child == 0) {
        char *arguments[] = {"/bin/sh", "-c", "printf ran > unlisted-shell-ran", NULL};
        execv(arguments[0], arguments);
        _exit(errno == EPERM || errno == EACCES ? 0 : 3);
    }
    int status;
    if (waitpid(child, &status, 0) != child || !WIFEXITED(status) || WEXITSTATUS(status) != 0 ||
        access("unlisted-shell-ran", F_OK) == 0) { return 4; }

    int preferences = open("../host-preferences.plist", O_WRONLY | O_TRUNC);
    if (preferences != -1) {
        close(preferences);
        return 5;
    }
    if (errno != EPERM && errno != EACCES) { return 6; }

    mach_port_t service;
    if (bootstrap_look_up(bootstrap_port, "com.apple.cfprefsd.agent", &service) == KERN_SUCCESS ||
        bootstrap_look_up(bootstrap_port, "com.apple.cfprefsd.daemon", &service) == KERN_SUCCESS) {
        return 7;
    }
    puts("The unlisted shell and preference effects were denied.");
    return 0;
}
"""
