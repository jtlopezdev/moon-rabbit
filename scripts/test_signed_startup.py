# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import unittest
from unittest.mock import Mock, patch

from check_signed_startup import terminal_shells, wait_for_shell


class SignedStartupTests(unittest.TestCase):
    def test_requires_the_installed_apps_own_terminal_shell(self):
        rows = """10 1 ttys000 -zsh
                  11 2 ?? /bin/zsh
                  12 2 ttys001 /bin/bash
                  13 2 ttys002 -zsh
                  14 2 ttys003 /bin/zsh"""
        self.assertEqual(terminal_shells(rows, 2, "zsh"), {"13", "14"})

    @patch("check_signed_startup.time.sleep")
    @patch("check_signed_startup.subprocess.check_output")
    def test_transient_shell_does_not_pass(self, ps, sleep):
        app = Mock(pid=2)
        app.poll.return_value = None
        ps.side_effect = ["", "3 2 ttys000 -zsh", "4 2 ttys001 -zsh", "4 2 ttys001 -zsh"]
        wait_for_shell(app, "zsh")
        self.assertEqual(ps.call_count, 4)

    def test_exit_and_timeout_fail(self):
        app = Mock(pid=2, returncode=1)
        app.poll.return_value = 1
        with self.assertRaisesRegex(RuntimeError, "exited"):
            wait_for_shell(app, "zsh")
        app.poll.return_value = None
        with patch("check_signed_startup.time.monotonic", side_effect=[0, 20]), self.assertRaisesRegex(
            RuntimeError, "did not keep"
        ):
            wait_for_shell(app, "zsh")
