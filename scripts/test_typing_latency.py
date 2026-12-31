# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

from contextlib import redirect_stderr, redirect_stdout
from io import StringIO
from unittest.mock import patch

from latency import compare
from script_fixture import ScriptCase


def measurement(p95, columns=86, renderer="Metal", output_bytes=200_000):
    # The p95 is the 57th of 60 samples. Three higher outliers leave it unchanged.
    return {
        "renderer": renderer,
        "samples_ms": [p95 + 30] * 3 + [p95] + [p95 - 20] * 56,
        "columns": columns,
        "rows": 26,
        "bytes": output_bytes,
        "seconds": 6.0,
        "cpu_percent": 14.0,
    }


def phase(prefix, builds=("base", "head", "head", "base")):
    return [(build, f"{prefix}{number}-{build}") for number, build in enumerate(builds, 1)]


class TypingLatencyTests(ScriptCase):
    def test_desktop_opt_in_is_required_before_creating_results(self):
        output = self.temporary() / "results"
        with (
            patch.dict("os.environ", {"MOON_RABBIT_ALLOW_DESKTOP": ""}),
            redirect_stderr(StringIO()) as error,
            self.assertRaises(SystemExit),
        ):
            compare.main(["base.app", "head.app", str(output)])
        self.assertIn("MOON_RABBIT_ALLOW_DESKTOP", error.getvalue())
        self.assertFalse(output.exists())

    def run_comparison(self, measurements, *, status=0, check_regression=True):
        root = self.temporary().resolve()
        output = root / "results"
        args = [str(root / "base.app"), str(root / "head.app"), str(output)]
        if check_regression:
            args.append("--check-regression")
        runs = iter(measurements)
        order = []

        def measure(app, _probe, directory):
            order.append((app.stem, directory.relative_to(output).as_posix()))
            directory.mkdir()
            return next(runs)

        with (
            redirect_stdout(StringIO()) as report,
            redirect_stderr(StringIO()) as annotations,
            patch.dict("os.environ", {"GITHUB_ACTIONS": "true", "MOON_RABBIT_ALLOW_DESKTOP": "1"}),
            patch.object(compare.subprocess, "run") as compile_probe,
            patch.object(compare, "measure", side_effect=measure),
        ):
            self.assertEqual(compare.main(args), status)
        self.assertEqual(compile_probe.call_count, 2)
        verdict = output / "verdict.txt"
        if check_regression:
            self.assertIn(f"**Verdict: {verdict.read_text().strip()}.**", report.getvalue())
        else:
            self.assertFalse(verdict.exists())
        self.assertIsNone(next(runs, None), "The planned measurements were not all used")
        return report.getvalue(), annotations.getvalue(), order

    def test_threshold_equality_passes_without_a_repeat(self):
        p95s = [43, 45, 44, 45, 44, 54, 53, 43]
        report, annotations, order = self.run_comparison(map(measurement, p95s))
        self.assertIn("Observed spread: 2.0 ms. Slowdown threshold: 10.0 ms.", report)
        self.assertIn("Paired p95 changes (head minus base): +10.0 ms, +10.0 ms", report)
        self.assertIn("No slowdown detected", report)
        self.assertEqual(annotations, "")
        self.assertEqual(order, phase("calibration/", ("base",) * 4) + phase("initial/"))

    def test_threshold_increases_with_observed_runner_variability(self):
        p95s = [43, 45, 44, 59, 44, 59, 58, 43]
        report, _, order = self.run_comparison(map(measurement, p95s))
        self.assertIn("Observed spread: 16.0 ms. Slowdown threshold: 16.0 ms.", report)
        self.assertIn("No slowdown detected", report)
        self.assertEqual(len(order), 8)

    def test_single_slow_pair_repeats_and_warns_if_inconclusive(self):
        p95s = [43, 45, 44, 45, 44.3, 43.7, 60.9, 44.9, 45, 46, 45, 44]
        report, annotations, order = self.run_comparison(map(measurement, p95s))
        self.assertIn("-0.6 ms, +16.0 ms", report)
        self.assertIn("## Confirmation comparison", report)
        self.assertIn("Verdict: Inconclusive", report)
        self.assertIn("::warning::Typing latency was inconclusive.", annotations)
        self.assertEqual(order[-4:], phase("confirmation/"))

    def test_slowdown_in_all_four_pairs_fails(self):
        p95s = [43, 45, 44, 45, 44, 55, 60, 43, 50, 63, 57, 45]
        report, annotations, order = self.run_comparison(map(measurement, p95s), status=1)
        self.assertIn("Verdict: Confirmed slowdown", report)
        self.assertEqual(annotations, "")
        self.assertEqual(len(order), 12)

    def test_inconsistent_measurements_fail_across_phases(self):
        first = [measurement(value) for value in (43, 45, 44, 45, 44, 58, 57, 43)]
        for invalid, message in (
            (measurement(44, columns=84), "same terminal dimensions"),
            (measurement(44, renderer="Core Graphics"), "base build changed renderers"),
            (measurement(44, output_bytes=0), "sustain output"),
        ):
            with self.subTest(invalid=invalid), self.assertRaisesRegex(RuntimeError, message):
                self.run_comparison(first + [invalid] + [measurement(44)] * 3)

    def test_diagnostic_comparison_keeps_its_report_and_results_layout(self):
        runs = [measurement(40, renderer="Core Graphics"), measurement(54),
                measurement(55), measurement(42, renderer="Core Graphics")]
        report, annotations, order = self.run_comparison(runs, check_regression=False)
        self.assertIn("## Typing under sustained output", report)
        self.assertIn("| base | Core Graphics | 120 |", report)
        self.assertIn("| head | Metal | 120 |", report)
        self.assertNotIn("Verdict", report)
        self.assertEqual(annotations, "")
        self.assertEqual(order, phase(""))
