# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Summarize the existing quality gate output without rerunning any checks."""
from html import escape
import json
import os
from pathlib import Path
import re


STEPS = {
    "tools": ("Prepare tools", "tools.log"),
    "checks": ("Check Moon Rabbit", "quality.log"),
    "select": ("Select smoke test", None),
    "install": ("Install pinned Codex CLI", None),
    "smoke": ("Exercise Codex in stock zsh", "smoke.log"),
}


def summarize(steps, directory):
    lines = ["## Quality", ""]
    for key, (name, filename) in STEPS.items():
        outcome = steps.get(key, {}).get("outcome")
        if outcome not in {"success", "failure"}:
            continue
        log = directory / filename if filename else None
        output = log.read_text(errors="replace") if log and log.is_file() else ""
        lines.append(f"- {name} — {outcome}")
        for match in re.finditer(r"(?m)^(?:.*?Test run with \d+ tests? in .*|First-party line coverage passed at .*)$", output):
            lines.append(f"  - {escape(match[0].strip())}")
        if outcome == "failure":
            _, _, stage = output.rpartition("\n==> ")
            if stage != output:
                title, _, stage = stage.partition("\n")
                lines.append(f"  - Stage: {escape(title)}")
            diagnostic = re.search(
                r"(?im)^.*(?:\bwarning:|\berror:|recorded an issue|LLVM Profile Error:|^FAIL:|^fatal:).*$",
                stage,
            )
            if diagnostic:
                lines.extend(["", f"<pre>{escape(diagnostic[0].strip()[:1200])}</pre>", ""])
    return "\n".join(lines)


if __name__ == "__main__":
    print(summarize(json.loads(os.environ["QUALITY_STEPS"]), Path(os.environ["RUNNER_TEMP"])))
