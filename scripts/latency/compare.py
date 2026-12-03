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


def measure(app, probe, directory):
    directory.mkdir()
    samples = directory / "samples.json"
    traffic = directory / "traffic.json"
    command = shlex.join(["exec", "/usr/bin/python3", str(HERE / "workload.py"), str(traffic)])
    env = {**os.environ, "DYLD_INSERT_LIBRARIES": str(probe), "MOON_RABBIT_BENCH_COMMAND": command,
           "MOON_RABBIT_BENCH_RESULT": str(samples)}
    executable = app / "Contents/MacOS/Moon Rabbit"
    with (directory / "app.log").open("w") as log:
        app_process = subprocess.Popen([executable], env=env, stdout=log, stderr=subprocess.STDOUT)
        try:
            deadline = time.monotonic() + 45
            while not (samples.exists() and traffic.exists()):
                if app_process.poll() is not None or time.monotonic() > deadline:
                    raise RuntimeError(f"Window probe did not finish. See {directory / 'app.log'}")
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
    samples = sorted(t for run in runs for t in run["samples_ms"])
    elapsed = sum(run["seconds"] for run in runs)
    mib_s = sum(run["bytes"] for run in runs) / (1024 ** 2 * elapsed)
    cpu = statistics.mean(run["cpu_percent"] for run in runs)
    return (f"| {label} | {len(samples)} | {statistics.median(samples):.1f} | "
            f"{samples[math.ceil(0.95 * len(samples)) - 1]:.1f} | {cpu:.1f} | {mib_s:.2f} |")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("base", type=Path)
    parser.add_argument("head", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory() as temporary:
        probe = Path(temporary) / "WindowProbe.dylib"
        subprocess.run(["xcrun", "clang", "-fobjc-arc", "-dynamiclib", "-Wall", "-Werror",
                        "-framework", "AppKit", "-framework", "ScreenCaptureKit", "-framework",
                        "CoreMedia", "-framework", "CoreVideo", "-o", probe, HERE / "WindowProbe.m"],
                       check=True)
        runs = {"base": [], "head": []}
        for n, label in enumerate(("base", "head", "head", "base"), 1):
            runs[label].append(measure(getattr(args, label).resolve(), probe, output / f"{n}-{label}"))
    grids = {(r["columns"], r["rows"]) for group in runs.values() for r in group}
    if len(grids) != 1 or any(r["bytes"] <= 0 for group in runs.values() for r in group):
        raise RuntimeError("The two builds must sustain output at the same terminal dimensions.")
    cols, rows = grids.pop()
    report = ["## Typing under sustained output", "", f"macOS {platform.mac_ver()[0]}, "
              f"{platform.machine()}, {cols} columns × {rows} rows. Two runs per build.", "",
              "| Build | Samples | Median ms | p95 ms | App CPU % | PTY MiB/s |",
              "|---|---:|---:|---:|---:|---:|", *(summarize(k, v) for k, v in runs.items())]
    print("\n".join(report))


if __name__ == "__main__":
    main()
