# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Launch the installed Developer ID build on a disposable GitHub-hosted Mac."""

import os
from pathlib import Path
import pwd
import subprocess
import sys
import time


def terminal_shells(processes, parent, shell):
    children = set()
    for row in processes.splitlines():
        fields = row.split(maxsplit=3)
        if len(fields) != 4:
            continue
        pid, ppid, tty, command = fields
        if ppid == str(parent) and tty.startswith("ttys") and Path(command).name.lstrip("-") == shell:
            children.add(pid)
    return children


def wait_for_shell(app, shell):
    previous = set()
    deadline = time.monotonic() + 20
    while time.monotonic() < deadline:
        if app.poll() is not None:
            raise RuntimeError(f"Signed app exited during startup with status {app.returncode}.")
        processes = subprocess.check_output(["ps", "-ax", "-o", "pid=,ppid=,tty=,comm="], text=True, timeout=5)
        current = terminal_shells(processes, app.pid, shell)
        if current & previous and app.poll() is None:
            return
        previous = current
        time.sleep(0.5)
    raise RuntimeError("Signed app did not keep a login shell running on a terminal.")


def main():
    if os.getenv("GITHUB_ACTIONS") != "true" or os.getenv("RUNNER_ENVIRONMENT") != "github-hosted":
        sys.exit("Only run the signed startup check on a disposable GitHub-hosted Mac.")
    executable = Path(sys.argv[1]) / "Contents/MacOS/Moon Rabbit"
    shell = Path(pwd.getpwuid(os.getuid()).pw_shell).name or "zsh"
    # The hardened app must run as shipped, without the ad hoc build's injected probe.
    with subprocess.Popen([executable], stdin=subprocess.DEVNULL) as app:
        try:
            wait_for_shell(app, shell)
            print("The signed app started a terminal with a live login shell.")
        finally:
            app.terminate()
            try:
                app.wait(timeout=5)
            except subprocess.TimeoutExpired:
                app.kill()


if __name__ == "__main__":
    main()
