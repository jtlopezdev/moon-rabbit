# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

from contextlib import redirect_stdout
from io import StringIO
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from check_release_startup import (
    SHELL_SOURCE, STARTUP_CONFIRMED, STARTUP_ISOLATED, compile_fixture, exercise_startup,
)


class ReleaseStartupTests(unittest.TestCase):
    def run_fixture(self, output="", returncode=0):
        with TemporaryDirectory() as temporary:
            directory = Path(temporary).resolve()
            executable = directory / "app-fixture"
            shell = directory / "fixture-shell"
            probe = directory / "fixture.dylib"
            process = subprocess.CompletedProcess([], returncode, stdout=output)
            with redirect_stdout(StringIO()), patch("subprocess.run", return_value=process) as run:
                exercise_startup(executable, probe, shell, directory)
            return run.call_args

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

    def test_a_clean_exit_without_probe_confirmation_fails(self):
        with self.assertRaisesRegex(RuntimeError, "startup probe did not confirm"):
            self.run_fixture()

    def test_a_confirmation_followed_by_failure_fails(self):
        with self.assertRaises(subprocess.CalledProcessError):
            self.run_fixture(f"{STARTUP_CONFIRMED}\n", returncode=1)

    def test_a_normal_launch_without_preferences_isolation_fails(self):
        with self.assertRaisesRegex(RuntimeError, "workspace preferences stayed in memory"):
            self.run_fixture(f"{STARTUP_CONFIRMED}\n")

    def test_missing_probe_cannot_run_an_unlisted_shell_or_change_host_preferences(self):
        with TemporaryDirectory() as temporary:
            directory = Path(temporary).resolve()
            scratch = directory / "scratch"
            scratch.mkdir()
            fixture = scratch / "fixture-shell"
            compile_fixture(SHELL_SOURCE, fixture)
            app_source = directory / "app-fixture.c"
            app_source.write_text(ISOLATION_ATTEMPT, encoding="ascii")
            executable = directory / "app-fixture"
            compile_fixture(app_source, executable)
            preferences = directory / "host-preferences.plist"
            preferences.write_bytes(b"original")
            original_mtime = preferences.stat().st_mtime_ns
            output = StringIO()
            with (
                redirect_stdout(output),
                self.assertRaisesRegex(RuntimeError, "startup probe did not confirm"),
            ):
                exercise_startup(executable, None, fixture, scratch)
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
