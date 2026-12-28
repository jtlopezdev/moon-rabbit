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
import sys
import tempfile
import time


HERE = Path(__file__).resolve().parent
RELEASE_ARCHITECTURE = "arm64"
COMPARISON_ORDER = ("base", "head", "head", "base")
MINIMUM_SLOWDOWN_MS = 10.0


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


def p95(samples):
    ordered = sorted(samples)
    return ordered[math.ceil(0.95 * len(ordered)) - 1]


def summarize(label, runs):
    renderer = runs[0]["renderer"]
    samples = [sample for run in runs for sample in run["samples_ms"]]
    elapsed = sum(run["seconds"] for run in runs)
    mib_s = sum(run["bytes"] for run in runs) / (1024 ** 2 * elapsed)
    cpu = statistics.mean(run["cpu_percent"] for run in runs)
    return (f"| {label} | {renderer} | {len(samples)} | {statistics.median(samples):.1f} | "
            f"{p95(samples):.1f} | {cpu:.1f} | {mib_s:.3f} |")


def collect_runs(apps, probe, directory, order):
    directory.mkdir(exist_ok=True)
    runs = {label: [] for label in apps}
    for n, label in enumerate(order, 1):
        runs[label].append(measure(apps[label], probe, directory / f"{n}-{label}"))
    return runs


def validate_runs(runs):
    measurements = [run for group in runs.values() for run in group]
    grids = {(run["columns"], run["rows"]) for run in measurements}
    if len(grids) != 1 or any(run["bytes"] <= 0 or run["seconds"] <= 0 for run in measurements):
        raise RuntimeError("All runs must sustain output at the same terminal dimensions.")
    for label, group in runs.items():
        if len({run["renderer"] for run in group}) != 1:
            raise RuntimeError(f"The {label} build changed renderers between runs.")
    return grids.pop()


def compare(title, apps, probe, directory, previous_runs):
    runs = collect_runs(apps, probe, directory, COMPARISON_ORDER)
    cols, rows = validate_runs({
        label: previous_runs.get(label, []) + group for label, group in runs.items()
    })
    report = [f"## {title}", "", f"macOS {platform.mac_ver()[0]}, "
              f"{RELEASE_ARCHITECTURE}, {cols} columns × {rows} rows. Two runs per build.", "",
              "| Build | Renderer | Samples | Median ms | p95 ms | App CPU % | PTY MiB/s |",
              "|---|---|---:|---:|---:|---:|---:|", *(summarize(k, v) for k, v in runs.items())]
    print("\n".join(report))
    return runs


def report_paired_deltas(runs):
    # Pair adjacent runs in opposite orders to reduce the effect of runner drift.
    deltas = tuple(
        p95(head["samples_ms"]) - p95(base["samples_ms"])
        for base, head in zip(runs["base"], runs["head"], strict=True)
    )
    print("\nPaired p95 changes (head minus base): " + ", ".join(f"{delta:+.1f} ms" for delta in deltas))
    return deltas


def report_verdict(output, verdict, detail=""):
    (output / "verdict.txt").write_text(verdict + "\n", encoding="utf-8")
    print(f"\n**Verdict: {verdict}.**{detail}")


def check_regression(apps, probe, output):
    calibration = collect_runs({"base": apps["base"]}, probe, output / "calibration", ("base",) * 4)
    validate_runs(calibration)
    baseline_p95s = [p95(run["samples_ms"]) for run in calibration["base"]]
    spread = max(baseline_p95s) - min(baseline_p95s)
    threshold = max(MINIMUM_SLOWDOWN_MS, spread)
    print("## Baseline calibration\n")
    print("Baseline-only p95s: " + ", ".join(f"{value:.1f} ms" for value in baseline_p95s))
    print(f"\nObserved spread: {spread:.1f} ms. Slowdown threshold: {threshold:.1f} ms.\n")

    first = compare("Initial comparison", apps, probe, output / "initial", calibration)
    deltas = report_paired_deltas(first)
    if max(deltas) <= threshold:
        report_verdict(output, "No slowdown detected")
        return 0

    print("\nA pair exceeded the threshold. Repeating the comparison.\n")
    previous = {**first, "base": calibration["base"] + first["base"]}
    repeat = compare("Confirmation comparison", apps, probe, output / "confirmation", previous)
    repeated_deltas = report_paired_deltas(repeat)
    if min(deltas + repeated_deltas) > threshold:
        report_verdict(output, "Confirmed slowdown", " All four pairs exceeded the threshold.")
        return 1

    report_verdict(output, "Inconclusive", " The slowdown did not reproduce in all four pairs.")
    if os.environ.get("GITHUB_ACTIONS") == "true":
        print("::warning::Typing latency was inconclusive. See the job summary for the paired results.",
              file=sys.stderr)
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("base", type=Path)
    parser.add_argument("head", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--check-regression", action="store_true",
                        help="Calibrate on the base build and fail on a confirmed p95 slowdown.")
    args = parser.parse_args(argv)
    if os.getenv("MOON_RABBIT_ALLOW_DESKTOP") != "1":
        parser.error("The benchmark opens windows. Use CI or explicitly set MOON_RABBIT_ALLOW_DESKTOP=1.")
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=False)
    apps = {"base": args.base.resolve(), "head": args.head.resolve()}
    with tempfile.TemporaryDirectory() as temporary:
        directory = Path(temporary)
        startup = directory / "StartProbe.o"
        probe = directory / "WindowProbe.dylib"
        target = f"{RELEASE_ARCHITECTURE}-apple-macos15.0"
        subprocess.run(["xcrun", "clang", "-target", target, "-Wall", "-Werror", "-c",
                        HERE / "StartProbe.c", "-o", startup], check=True)
        subprocess.run(["xcrun", "swiftc", "-target", target, "-swift-version", "6", "-O",
                        "-warnings-as-errors", "-module-cache-path", directory / "ModuleCache",
                        "-emit-library", HERE / "WindowProbe.swift", startup, "-o", probe], check=True)
        if args.check_regression:
            return check_regression(apps, probe, output)
        compare("Typing under sustained output", apps, probe, output, {})
        return 0


if __name__ == "__main__":
    sys.exit(main())
