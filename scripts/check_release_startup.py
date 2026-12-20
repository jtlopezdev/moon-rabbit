# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Exercise the packaged app's normal launch with a controlled login shell."""

import argparse
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory


STARTUP_CONFIRMED = "Release startup confirmed the app menu and Moon Prism terminal window."
EXPERIMENT_CONFIRMED = "Experimental startup confirmed Moon Prism, Copy Activity and isolated preferences."
STARTUP_ISOLATED = "Release startup kept workspace preferences in memory."
QUALITY_SOURCES = Path(__file__).resolve().parent / "quality"
PROBE_SOURCE = QUALITY_SOURCES / "ReleaseStartupProbe.m"
SHELL_SOURCE = QUALITY_SOURCES / "ReleaseStartupShell.c"


def startup_profile(executable, shell, directory):
    root, app, fixture = (
        json.dumps(str(path), ensure_ascii=False) for path in (directory, executable, shell)
    )
    return f"""(version 1)
(allow default)
(deny network*)
(deny file-write*)
(allow file-write* (subpath {root})
    (literal "/dev/null") (literal "/dev/ptmx") (literal "/dev/tty")
    (regex #"^/dev/ttys[0-9]+$"))
(deny mach-lookup (global-name "com.apple.cfprefsd.agent" "com.apple.cfprefsd.daemon"))
(deny process-exec)
(allow process-exec (literal {app}) (literal {fixture}))
"""


def exercise_startup(executable, probe, shell, directory, *, experimental=False):
    # Install the sandbox before launching any app code. A missing probe must
    # never let the real login shell run or let cfprefsd save the workspace.
    profile = directory / "startup.sb"
    profile.write_text(startup_profile(executable, shell, directory), encoding="utf-8")
    environment = {
        "HOME": str(directory),
        "CFFIXED_USER_HOME": str(directory),
        "TMPDIR": str(directory),
        "PATH": "/usr/bin:/bin",
        # Release must launch the login shell even when the test script is set.
        "MOON_RABBIT_ACCESSIBILITY_SCRIPT": ":",
        "MOON_RABBIT_STARTUP_SHELL": str(shell),
    }
    result = subprocess.run(
        ["/usr/bin/sandbox-exec", "-f", profile, shell, "--launch", executable, str(probe or "")],
        cwd=directory, env=environment, text=True, stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT, timeout=20,
    )
    print(result.stdout, end="")
    result.check_returncode()
    output = result.stdout.splitlines()
    confirmation = EXPERIMENT_CONFIRMED if experimental else STARTUP_CONFIRMED
    if confirmation not in output:
        raise RuntimeError("The startup probe did not confirm the app menu and terminal window.")
    if STARTUP_ISOLATED not in output:
        raise RuntimeError("The startup probe did not confirm that workspace preferences stayed in memory.")


def compile_fixture(source, output, *flags):
    subprocess.run(
        ["xcrun", "--sdk", "macosx", "clang", "-arch", "arm64", "-mmacosx-version-min=15.0",
         "-Wall", "-Wextra", "-Werror", *flags, source, "-o", output],
        env={**os.environ, "TMPDIR": str(output.parent)},
        check=True,
    )


def check_app(app, *, experimental=False):
    name = "Experimental Moon Rabbit" if experimental else "Moon Rabbit"
    executable = (app / "Contents/MacOS" / name).resolve(strict=True)
    with TemporaryDirectory(prefix="moon-rabbit-startup.") as temporary:
        directory = Path(temporary).resolve()
        probe = directory / "startup.dylib"
        shell = directory / "fixture-shell"
        compile_fixture(PROBE_SOURCE, probe, "-fobjc-arc", "-dynamiclib", "-framework", "AppKit")
        compile_fixture(SHELL_SOURCE, shell)
        exercise_startup(executable, probe, shell, directory, experimental=experimental)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("experimental", type=Path, nargs="?")
    args = parser.parse_args()
    check_app(args.app)
    if args.experimental:
        check_app(args.experimental, experimental=True)


if __name__ == "__main__":
    main()
