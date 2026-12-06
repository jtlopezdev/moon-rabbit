# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Compare two optimized Moon Rabbit.app bundles on the same Mac and retain every sample."""
import argparse
import json
import math
import os
from pathlib import Path
import platform
import shlex
import statistics
import subprocess
import tempfile
import time


HERE = Path(__file__).resolve().parent
RELEASE_ARCHITECTURE = "arm64"


def measure(app, probe, directory):
    directory.mkdir()
    samples = directory / "samples.json"
    traffic = directory / "traffic.json"
    startup = directory / "workload-startup.log"
    command = shlex.join(["exec", "/usr/bin/python3", str(HERE / "workload.py"), str(traffic)])
    env = {**os.environ, "DYLD_INSERT_LIBRARIES": str(probe), "MOON_RABBIT_BENCH_COMMAND": command,
           "MOON_RABBIT_BENCH_RESULT": str(samples)}
    executable = app / "Contents/MacOS/Moon Rabbit"
    # A persistent scrollbar changes the grid. Use the same overlay style in both builds.
    arguments = [executable, "-AppleShowScrollBars", "WhenScrolling"]
    with (directory / "app.log").open("w") as log:
        app_process = subprocess.Popen(arguments, env=env, stdout=log, stderr=subprocess.STDOUT)
        try:
            deadline = time.monotonic() + 45
            while not (samples.exists() and traffic.exists()):
                status = app_process.poll()
                if status is not None or time.monotonic() > deadline:
                    reason = f"exited with status {status}" if status is not None else "timed out"
                    progress = startup.read_text().strip() if startup.exists() else "No PTY startup log."
                    raise RuntimeError(f"Window probe {reason}.\n{progress}\nSee {directory / 'app.log'}")
                time.sleep(0.05)
        finally:
            if app_process.poll() is None:
                app_process.terminate()
                try:
                    app_process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    app_process.kill()
                    app_process.wait()
    return json.loads(samples.read_text()) | json.loads(traffic.read_text())


def summarize(label, runs):
    renderers = {run["renderer"] for run in runs}
    if len(renderers) != 1:
        raise RuntimeError(f"The {label} build changed renderers between runs.")
    renderer = renderers.pop()
    samples = sorted(t for run in runs for t in run["samples_ms"])
    elapsed = sum(run["seconds"] for run in runs)
    mib_s = sum(run["bytes"] for run in runs) / (1024 ** 2 * elapsed)
    cpu = statistics.mean(run["cpu_percent"] for run in runs)
    return (f"| {label} | {renderer} | {len(samples)} | {statistics.median(samples):.1f} | "
            f"{samples[math.ceil(0.95 * len(samples)) - 1]:.1f} | {cpu:.1f} | {mib_s:.3f} |")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("base", type=Path)
    parser.add_argument("head", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory() as temporary:
        directory = Path(temporary)
        startup = directory / "StartProbe.o"
        probe = directory / "WindowProbe.dylib"
        target = f"{RELEASE_ARCHITECTURE}-apple-macos26.0"
        subprocess.run(["xcrun", "clang", "-target", target, "-Wall", "-Werror", "-c",
                        HERE / "StartProbe.c", "-o", startup], check=True)
        subprocess.run(["xcrun", "swiftc", "-target", target, "-swift-version", "6", "-O",
                        "-warnings-as-errors", "-module-cache-path", directory / "ModuleCache",
                        "-emit-library", HERE / "WindowProbe.swift", startup, "-o", probe], check=True)
        runs = {"base": [], "head": []}
        for n, label in enumerate(("base", "head", "head", "base"), 1):
            runs[label].append(measure(getattr(args, label).resolve(), probe, output / f"{n}-{label}"))
    grids = {(r["columns"], r["rows"]) for group in runs.values() for r in group}
    if len(grids) != 1 or any(r["bytes"] <= 0 for group in runs.values() for r in group):
        raise RuntimeError("The two builds must sustain output at the same terminal dimensions.")
    cols, rows = grids.pop()
    report = ["## Typing under sustained output", "", f"macOS {platform.mac_ver()[0]}, "
              f"{RELEASE_ARCHITECTURE}, {cols} columns × {rows} rows. Two runs per build.", "",
              "| Build | Renderer | Samples | Median ms | p95 ms | App CPU % | PTY MiB/s |",
              "|---|---|---:|---:|---:|---:|---:|", *(summarize(k, v) for k, v in runs.items())]
    print("\n".join(report))


if __name__ == "__main__":
    main()
