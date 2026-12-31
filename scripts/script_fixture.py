# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Test command entry points with private workspaces and real subprocesses."""

from contextlib import redirect_stderr, redirect_stdout
from io import StringIO
from itertools import takewhile
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
import textwrap
import unittest
from unittest.mock import patch


SCRIPTS = Path(__file__).resolve().parent
WORKFLOW = SCRIPTS.parent / ".github/workflows/quality.yml"
NONZERO = object()


def copy_scripts(root, *names):
    directory = root / "scripts"
    for name in names:
        destination = directory / name
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(SCRIPTS / name, destination)
    return directory


def fixture(path, contents="", *, mode=None):
    """Create a synthetic file and its directories, then return its path."""
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(contents.encode("utf-8") if isinstance(contents, str) else contents)
    if mode is not None:
        path.chmod(mode)
    return path


def stub_tool(path, script):
    fixture(path, f"#!/bin/bash\n{script.rstrip()}\n", mode=0o755)


class ScriptCase(unittest.TestCase):
    def temporary(self, **options):
        directory = TemporaryDirectory(**options)
        self.addCleanup(directory.cleanup)
        return Path(directory.name)

    def start_patch(self, patcher):
        value = patcher.start()
        self.addCleanup(patcher.stop)
        return value

    def reject_each(self, operation, *examples, error=ValueError, message=None):
        """Check every invalid input separately, even when one is unexpectedly accepted."""
        self.assertTrue(examples, "No rejection cases supplied")
        for example in examples:
            with self.subTest(example=example):
                if message is None:
                    self.assertRaises(error, operation, example)
                else:
                    self.assertRaisesRegex(error, message, operation, example)

    def assert_text(self, text, *required, absent=()):
        """Report the exact missing or unexpected fragments of a workflow or response."""
        for fragment in required:
            self.assertIn(fragment, text)
        for fragment in absent:
            self.assertNotIn(fragment, text)

    def cli(self, main, *args, status=None, exits=False, stdin=""):
        """Run a real entry point with process-local collaborators mocked by the caller."""
        with (
            patch("sys.argv", list(map(str, args))), patch("sys.stdin", StringIO(stdin)),
            redirect_stdout(StringIO()) as output, redirect_stderr(StringIO()) as error,
        ):
            if exits:
                with self.assertRaises(SystemExit) as failure:
                    main()
                result = failure.exception.code
            else:
                result = main()
        self.assertEqual(result, status, error.getvalue())
        return output.getvalue(), error.getvalue()

    def command(self, *args, status=0, error=None, timeout=10, **options):
        result = subprocess.run(args, text=True, capture_output=True, timeout=timeout, **options)
        if status is NONZERO:
            self.assertNotEqual(result.returncode, 0, result)
        else:
            self.assertEqual(result.returncode, status, result)
        if error is not None:
            self.assertIn(error, result.stderr)
        return result

    def run_step(self, name, *, workflow=WORKFLOW, status=0, cwd=None, **environment):
        # Extract just the named literal block. Refuse to follow a missing run into another step.
        step = workflow.read_text().split(f"      - name: {name}\n")[1].split("\n      - ")[0]
        lines = step.split("        run: |\n")[1].splitlines()
        script = textwrap.dedent("\n".join(takewhile(lambda line: line.startswith("          ") or not line, lines)))
        if not script.strip():
            raise ValueError(f"Missing Bash in {name}")
        return self.command("/bin/bash", "--noprofile", "--norc", "-eo", "pipefail", "-c", script,
                            cwd=cwd, env=environment, timeout=5, status=status)
