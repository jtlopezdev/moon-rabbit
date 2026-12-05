# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Check exception scope and reasons using SwiftLint's own directive parser."""

import json
from pathlib import Path
import re
import subprocess
import sys
from tempfile import TemporaryDirectory


DISABLE = re.compile(r"swiftlint:[^\S\r\n]*disable\b(?=([^\r\n]*))")
SINGLE_LINE = re.compile(r":(?:next|this|previous) +\S")


def probe_action(match):
    declaration, _, reason = match[1].partition(" - ")
    if SINGLE_LINE.match(declaration) and reason.strip():
        return "swiftlint:enable"
    return "swiftlint:invalid"


def check(swiftlint, files):
    # In temporary copies, mark invalid exceptions with an invalid action and turn
    # valid disables into enables so they cannot suppress this check. SwiftLint
    # decides which occurrences are directives, including inside interpolation.
    with TemporaryDirectory() as temporary:
        directory = Path(temporary).resolve()
        probes = []
        for path in files:
            original = path.read_text(encoding="utf-8")
            source, count = DISABLE.subn(probe_action, original)
            if count:
                probe = directory / path.relative_to(Path.cwd())
                probe.parent.mkdir(parents=True, exist_ok=True)
                probe.write_text(source, encoding="utf-8")
                probes.append(probe)

        if not probes:
            return 0
        result = subprocess.run(
            [swiftlint, "lint", "--only-rule", "invalid_swiftlint_command", "--strict",
             "--no-cache", "--quiet", "--reporter", "json", *probes], capture_output=True, text=True,
        )
        print(result.stderr, file=sys.stderr, end="")
        if result.returncode == 2:
            for issue in json.loads(result.stdout):
                path = Path(issue["file"]).relative_to(directory)
                print(f"{path}:{issue['line']}:{issue['character']}: error: A lint exception "
                      "requires next, this, or previous and an inline reason after ' - '.")
        elif result.returncode:
            print(result.stdout, file=sys.stderr, end="")
        return result.returncode


if __name__ == "__main__":
    sys.exit(check(sys.argv[1], [Path(name).resolve() for name in sys.argv[2:]]))
