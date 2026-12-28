# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Agree on test assignments across independently built UI test suites."""

import hashlib
import json
import math
from pathlib import Path
import sys

from partition_tests import discovered_tests


# Rounded median seconds on macos-26 across the six full 24-test runs through PR #180.
# These estimates only determine scheduling. Xcode discovers the tests to run.
SECONDS = {
    "testCancelClipboardRequestsWithEscapeAndReturn": 25,
    "testEscapeFromReplacePreservesTheExistingExport": 21,
    "testInsertFilePathsWithoutDragging": 19,
    "testJumpToWaitingTabClearsItsBadgeAfterAcknowledgement": 16,
    "testJumpToWaitingTerminalFromFind": 9,
    "testMixedFileDrag": 9,
    "testRenameSheetReturnsToTheTerminalAfterEscapeAndReturn": 19,
    "testReplaceSavesTheReviewedScrollback": 19,
    "testScrollAndCancelALongFileDestinationFromTheKeyboard": 13,
    "testSwitchPaneAccessibility": 3,
    "testTabWithNeedsInputBadge": 12,
    # Combined workflows from a full local run on macOS 27.3.
    "testEscapeAndReturnCancelOpeningALocalFile": 21,
    # Combined foreground journeys measured alongside the hidden AppKit cases.
    "testTerminalWindowBeforeAndAfterSplit": 12,
    "testTerminalCommandsWithTheAboutPanelKey": 19,
    "testEscapeAndReleaseOutsideClosePreserveWaitingInput": 23,
    "testKeptSelectionAndVisibleTextPreserveFocusAndClipboard": 21,
    "testCopyAtTheMarginPreservesTheLastWriteAcrossAnEmptySelection": 16,
    "testFindSwitchCloseAndReturnToLive": 23,
    "testSwitchPaneRestoresFocusOnEscapeAndRoutesReturnToTheExactPane": 20,
    # Foreground shared-selection journeys, local macOS 27.3.1.
    "testSharedSelectionQuestionCopyAndReveal": 22,
    "testChoosingAPaneInsideTheDraftKeepsTheQuestion": 16,
    "testPairedDraftAfterRedrawReturnsToTheInvokingPane": 44,
    "testReviewAndInsertWithKeyboardLeaveSubmissionToTheCLI": 18,
    "testTabFromTheQuestionCanInspectTheExactAndQueuedPrompts": 19,
    "testCheckARecordedCommandAndAskAboutOneRow": 35,
}
DEFAULT_SECONDS = 12
TARGET_SECONDS = 180
MAX_RUNNERS = 4


def estimate(identifier):
    name = identifier.rsplit("/", 1)[-1].removesuffix("()")
    return SECONDS.get(name, DEFAULT_SECONDS)


def plan(enumeration):
    tests = discovered_tests(enumeration)
    if enumeration["values"][0]["disabledTests"]:
        raise ValueError("Accessibility tests must all be enabled.")
    if any(not test.startswith("MoonRabbitUITests/") or test.count("/") != 2 for test in tests):
        raise ValueError("Expected fully qualified MoonRabbitUITests identifiers.")

    count = min(MAX_RUNNERS, len(tests), math.ceil(sum(map(estimate, tests)) / TARGET_SECONDS))
    groups = [[] for _ in range(count)]
    totals = [0] * count
    for test in sorted(tests, key=lambda name: (-estimate(name), name)):
        index = min(range(count), key=totals.__getitem__)
        groups[index].append(test)
        totals[index] += estimate(test)
    if any(not group for group in groups) or sorted(sum(groups, [])) != sorted(tests):
        raise ValueError("Each accessibility test must have exactly one runner.")
    return groups


def main():
    directory = Path(sys.argv[1])
    enumeration = json.loads((directory / "tests.json").read_text(encoding="utf-8"))
    groups = plan(enumeration)
    indices = list(range(1, len(groups) + 1))
    report = json.dumps({"groups": indices, "assignments": groups}) + "\n"
    (directory / "plan.json").write_text(report, encoding="utf-8")
    if len(sys.argv) > 2 and Path(sys.argv[2]).read_text(encoding="utf-8") != report:
        raise SystemExit("Worker discovered a different accessibility test plan.")
    for index, tests in zip(indices, groups):
        (directory / f"group-{index}").write_text("\n".join(tests) + "\n", encoding="utf-8")
    identifiers = sorted(sum(groups, []))
    selection = ("\n".join(identifiers) + "\n").encode("utf-8")
    (directory / "all").write_bytes(selection)
    # Keep stdout reserved for the GitHub matrix. Compare suites independent of grouping.
    print(f"Accessibility discovery: {len(identifiers)} tests, SHA-256 {hashlib.sha256(selection).hexdigest()}",
          file=sys.stderr)
    print(json.dumps(indices))


if __name__ == "__main__":
    main()
