import os
import platform
from contextlib import contextmanager
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tempfile
import time


LEGACY = "local.moonrabbit.app"
CURRENT = "io.github.jtlopezdev.moonrabbit"
SWIFT = """
import AppKit

@main
@MainActor
struct AppProbe {
    static func main() async throws {
        let args = CommandLine.arguments
        if args[1] == "open" {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.createsNewApplicationInstance = true
            let app = try await NSWorkspace.shared.openApplication(
                at: URL(fileURLWithPath: args[2]), configuration: configuration)
            print(app.processIdentifier)
            return
        }
        guard let pid = Int32(args[2]),
            let app = NSRunningApplication(processIdentifier: pid), app.terminate()
        else { exit(1) }
    }
}
"""


def command(*args):
    return subprocess.check_output(args, text=True, timeout=25).strip()


def wait_for(label, predicate):
    end = time.monotonic() + 10
    while time.monotonic() < end:
        result = predicate()
        if result:
            return result
        time.sleep(0.1)
    raise RuntimeError(f"Timed out waiting for {label}")


def theme(domain):
    result = subprocess.run(["defaults", "read", domain, "terminalTheme"],
                            capture_output=True, text=True, timeout=10)
    return result.stdout.strip() if result.returncode == 0 else None


def child_shell(pid):
    for entry in command("ps", "-axo", "pid=,ppid=,tty=").splitlines():
        child, parent, tty = entry.split()
        if int(parent) == pid and tty not in ("?", "??", "-"):
            return int(child)
    return None


def gone(pid):
    return subprocess.run(["ps", "-p", str(pid), "-o", "pid="],
                          capture_output=True, timeout=5).returncode != 0


@contextmanager
def running(probe, app_path):
    pid = int(command(probe, "open", app_path))
    try:
        child = wait_for("PTY shell", lambda: child_shell(pid))
        yield
        command(probe, "quit", str(pid))
        wait_for("Moon Rabbit to quit", lambda: gone(pid))
        wait_for("PTY shell to exit", lambda: gone(child))
    finally:
        if not gone(pid):
            try:
                subprocess.run([probe, "quit", str(pid)], check=False, timeout=5)
                wait_for("rehearsal cleanup", lambda: gone(pid))
            except (subprocess.SubprocessError, RuntimeError):
                if not gone(pid):
                    os.kill(pid, signal.SIGTERM)


def install(source, destination, domain):
    if destination.exists():
        shutil.rmtree(destination)
    subprocess.run(["ditto", source, destination], check=True, timeout=20)
    info = destination / "Contents/Info.plist"
    assert command("plutil", "-extract", "CFBundleIdentifier", "raw", "-o", "-", info) == domain
    subprocess.run(["codesign", "--verify", "--deep", "--strict", destination], check=True, timeout=20)


def rehearse(candidate, older_zip):
    assert platform.machine() == "arm64" and platform.mac_ver()[0].split(".")[0] == "26"
    assert theme(LEGACY) is None and theme(CURRENT) is None, "Expected a clean runner"
    with tempfile.TemporaryDirectory(prefix="moon-rabbit-install-") as directory:
        root = Path(directory)
        probe = root / "AppProbe"
        source = root / "AppProbe.swift"
        source.write_text(SWIFT, encoding="utf-8")
        subprocess.run(["xcrun", "swiftc", "-parse-as-library", "-swift-version", "6",
                        "-warnings-as-errors", source, "-o", probe], check=True, timeout=120)
        installed = root / "Moon Rabbit.app"
        install(candidate, installed, CURRENT)
        info = installed / "Contents/Info.plist"
        assert command("plutil", "-extract", "CFBundleShortVersionString", "raw", "-o", "-", info) == "0.1.0"
        assert command("plutil", "-extract", "CFBundleVersion", "raw", "-o", "-", info) == "1"
        with running(probe, installed):
            assert theme(CURRENT) is None
        print(f"Clean install opened and quit on macOS {platform.mac_ver()[0]} arm64.")

        previous = root / "previous"
        subprocess.run(["ditto", "-x", "-k", older_zip, previous], check=True, timeout=20)
        install(previous / "Moon Rabbit.app", installed, LEGACY)
        with running(probe, installed):
            pass
        command("defaults", "write", LEGACY, "terminalTheme", "-string", "mercuryMist")
        install(candidate, installed, CURRENT)
        with running(probe, installed):
            wait_for("legacy theme migration", lambda: theme(CURRENT) == "mercuryMist")
        assert theme(LEGACY) == "mercuryMist"
        command("defaults", "write", LEGACY, "terminalTheme", "-string", "venusRibbon")
        with running(probe, installed):
            assert theme(CURRENT) == "mercuryMist"
        print("Replacing the earlier preview preserved its theme and kept the migrated choice after relaunch.")


if __name__ == "__main__":
    rehearse(*map(Path, sys.argv[1:]))
