# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Require the evidence written by a completed CI test command."""

import argparse
from pathlib import Path
import re
import sys


def require_record(path):
    if not path.is_file() or path.stat().st_size == 0:
        raise ValueError(f"Missing or empty test record {path}")


def require_quality_results(directory):
    require_record(directory / "coverage.json")
    batches = sorted(
        path for path in (directory / "test-batches").glob("Tests-*")
        if re.fullmatch(r"Tests-[0-9]{3,}", path.name)
    )
    if not batches:
        raise ValueError(f"No Debug batch selections in {directory / 'test-batches'}")
    for batch in batches:
        require_record(batch)
        require_record(directory / f"{batch.name}.xcresult" / "Info.plist")
    require_record(directory / "release-test-selection")
    require_record(directory / "Tests-Release.xcresult" / "Info.plist")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kind", choices=("quality", "smoke"))
    parser.add_argument("results")
    args = parser.parse_args()
    directory = Path(args.results)
    try:
        if not args.results.strip() or not directory.is_dir():
            raise ValueError(f"Expected a {args.kind} results directory, got {args.results!r}")
        if args.kind == "quality":
            require_quality_results(directory)
        else:
            require_record(directory / "test-selection")
            require_record(directory / "Tests.xcresult" / "Info.plist")
    except (OSError, ValueError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
