# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest


ROOT = Path(__file__).resolve().parents[1]


class LintExceptionTests(unittest.TestCase):
    def test_pinned_parser_distinguishes_real_unsupported_exceptions(self):
        swiftlint = subprocess.check_output(
            [ROOT / "scripts/install-swiftlint", "--path"], text=True,
        ).strip()
        fixtures = {
            "Allowed": """// swiftlint:disable:next force_unwrapping - Fixture value is present.
let first = value!
let second = value! // swiftlint:disable:this force_unwrapping - Same invariant.
let third = value!
// swiftlint:disable:previous force_unwrapping - Same invariant.
""",
            "Examples": '''let inline = "// swiftlint:disable file_length"
let raw = #"""
// swiftlint:disable all
"""#
/// swiftlint:disable all
/* // swiftlint:disable all */
''',
            "Range": """// swiftlint:disable force_unwrapping - Has a reason but spans lines.
let first = value!
let second = value!
// swiftlint:enable force_unwrapping
""",
            "File": "// swiftlint:disable file_length\n",
            "MissingReason": 'let value = "swiftlint:disable all" // swiftlint:disable:this all\n',
            "BlankReason": "// swiftlint:disable:next force_try -   \n",
            "SelfSuppression": """// swiftlint:disable:next invalid_swiftlint_command - Fixture.
// swiftlint: disable all
""",
        }
        with TemporaryDirectory() as directory:
            for name, contents in fixtures.items():
                (Path(directory) / f"{name}.swift").write_text(contents, encoding="utf-8")
            result = subprocess.run(
                [sys.executable, "-B", ROOT / "scripts/check_lint_exceptions.py", swiftlint,
                 *sorted(Path(directory).glob("*.swift"))],
                cwd=directory, text=True, capture_output=True, timeout=15,
            )
        self.assertEqual(result.returncode, 2, result.stderr)
        diagnostics = {line.split(":", 2)[0] for line in result.stdout.splitlines()}
        self.assertEqual(diagnostics, {
            "Range.swift", "File.swift", "MissingReason.swift", "BlankReason.swift", "SelfSuppression.swift",
        })
