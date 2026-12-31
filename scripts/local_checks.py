# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Plan local builds and individual foreground audits without starting Xcode."""

import argparse
import os
import subprocess
import sys


class Audit:
    def __init__(self, area, seconds, *controls):
        self.fixture = f"UITests/Terminal{area}AuditTests.swift"
        self.seconds = seconds
        self.controls = {f"Sources/{name}.swift" for name in controls}


# Only these UI controls and the audit's own file qualify for local replay.
# CI discovers every audit. None means use its default duration estimate.
# Times are medians on macos-26 through PR #180 and individual timings for the
# combined foreground journeys on macOS 27.3 and 27.3.1.
AUDITS = {
    "testTerminalWindowBeforeAndAfterSplit": Audit(
        "Accessibility", 12,
        "TerminalWindow", "TerminalWindowChrome", "TerminalWindowPresentation", "TerminalWindowController",
        "TerminalPaneResize", "Prism/TerminalFindControls", "TerminalControls",
    ),
    "testJumpToWaitingTerminalFromFind": Audit("Accessibility", 9, "TerminalAttentionNavigation", "Prism/PrismFind"),
    "testTabWithNeedsInputBadge": Audit("Accessibility", 12, "TerminalTabBadge"),
    "testTerminalCommandsWithTheAboutPanelKey": Audit(
        "Accessibility", 19, "AboutMoonRabbit", "TerminalFocusedCommands", "TerminalWindowSelection",
    ),
    "testMixedFileDrag": Audit("Accessibility", 9, "TerminalFilePromises", "Prism/TerminalDropItems"),
    "testSwitchPaneRestoresFocusOnEscapeAndRoutesReturnToTheExactPane": Audit(
        "Accessibility", 20, "TerminalPanePicker", "TerminalPanePickerRouting", "TerminalControls",
    ),
    "testSwitchPaneAccessibility": Audit(
        "Accessibility", 3, "TerminalPanePicker", "TerminalPanePickerCell", "TerminalControls",
    ),
    "testCancelClipboardRequestsWithEscapeAndReturn": Audit("Clipboard", 25, "Prism/PrismClipboard", "TerminalAlert"),
    "testCheckARecordedCommandAndAskAboutOneRow": Audit("Codex", 35, "Codex/CodexPairCommand", "TerminalDraftCheck"),
    "testCopyActivityControlsAndKeyboardFocus": Audit(
        "CopyActivity", None, "TerminalCopyActivity", "TerminalApplicationMenu",
    ),
    "testCopyAtTheMarginPreservesTheLastWriteAcrossAnEmptySelection": Audit(
        "CopyActivity", 16, "Prism/TerminalSelectionCopy", "TerminalSelectionMenu",
    ),
    "testPairedDraftAfterRedrawReturnsToTheInvokingPane": Audit(
        "Draft", 44, "TerminalDraftPairing", "TerminalDraftPanel", "TerminalDraftBar",
    ),
    "testTabFromTheQuestionCanInspectTheExactAndQueuedPrompts": Audit(
        "DraftChoice", 19, "SharedPromptPreview", "TerminalDraftKeyboard", "TerminalReadingViews",
    ),
    "testReviewAndInsertWithKeyboardLeaveSubmissionToTheCLI": Audit(
        "DraftChoice", 18, "TerminalDraftReview", "TerminalDraftKeyboard", "TerminalInsertionMenu",
    ),
    "testChoosingAPaneInsideTheDraftKeepsTheQuestion": Audit(
        "DraftChoice", 16, "TerminalDraftMenu", "SharedDraftActions",
    ),
    "testEngineActivitySnapshotAndRecordingControls": Audit(
        "Engine", None, "TerminalActivityPanel", "TerminalControls",
    ),
    "testKeptSelectionAndVisibleTextPreserveFocusAndClipboard": Audit(
        "Engine", 21,
        "TerminalReadingCommands", "TerminalReadingWindow", "TerminalReadingWindows", "TerminalReadingViews",
        "TerminalReadingWrap", "TerminalControls",
    ),
    "testEscapeFromReplacePreservesTheExistingExport": Audit("Export", 21, "TerminalScrollbackExport"),
    "testReplaceSavesTheReviewedScrollback": Audit("Export", 19, "TerminalScrollbackExport"),
    "testInsertFilePathsWithoutDragging": Audit("FileInsertion", 19, "TerminalFilePicker"),
    "testEscapeAndReturnCancelOpeningALocalFile": Audit("FileLink", 21, "Prism/PrismLinks"),
    "testScrollAndCancelALongFileDestinationFromTheKeyboard": Audit(
        "FileLink", 13, "Prism/PrismLinks", "Prism/TerminalTextLabel",
    ),
    "testFindSwitchCloseAndReturnToLive": Audit(
        "Keyboard", 23, "Prism/PrismFind", "Prism/TerminalFindControls", "TerminalWindowFocus",
        "TerminalMainMenu", "TerminalControls",
    ),
    "testJumpToWaitingTabClearsItsBadgeAfterAcknowledgement": Audit(
        "Keyboard", 16, "TerminalAttentionNavigation", "TerminalTabBadge",
    ),
    "testEscapeAndReleaseOutsideClosePreserveWaitingInput": Audit("Keyboard", 23, "TerminalCloseConfirmation"),
    "testClickingSplitPaneSendsTypingOnlyToThatPane": Audit("PaneClick", None, "TerminalPane", "TerminalWindowFocus"),
    "testClickingSplitPaneWhileAboutIsKey": Audit("PaneClick", None, "AboutMoonRabbit", "TerminalWindowFocus"),
    "testAskFromKeptTextPreservesSearchAndTheNextKey": Audit(
        "Sharing", None, "TerminalKeptQuestion", "TerminalAskButton",
    ),
    "testSharedSelectionQuestionCopyAndReveal": Audit(
        "Sharing", 22,
        "TerminalSelectionSharing", "TerminalSharingCommands", "TerminalSharingSidebar",
        "SharedSelectionLayout", "SharedSelectionStyle", "TerminalCitation", "TerminalControls",
    ),
    "testRenameSheetReturnsToTheTerminalAfterEscapeAndReturn": Audit("TabRename", 19, "TerminalTabRename"),
    "testRightClickRenamesOnlyTheClickedBackgroundTab": Audit("TabRename", None, "TerminalTabRename", "TerminalMenus"),
}


def changed_paths(base):
    # Compare the actual working tree (including the index) to one commit.
    # Preserve both sides of renames, and never interpret a filename as a line.
    commit = subprocess.check_output(
        ["git", "rev-parse", "--verify", "--end-of-options", f"{base}^{{commit}}"], text=True,
    ).strip()
    tracked = subprocess.check_output(["git", "diff", "--name-only", "--no-renames", "-z", commit, "--"])
    new = subprocess.check_output(["git", "ls-files", "--others", "--exclude-standard", "-z"])
    return {os.fsdecode(path) for path in (tracked + new).split(b"\0") if path}


def desktop_tests(paths):
    selected = {}
    for test, audit in AUDITS.items():
        matches = paths & (audit.controls | {audit.fixture})
        if matches:
            selected[test] = sorted(matches)
    return selected


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--test", help="Require one matching desktop audit and print its Xcode identifier")
    action.add_argument("--build", action="store_true", help="Report whether to compile app test targets")
    args = parser.parse_args()
    paths = changed_paths(os.environ.get("MOON_RABBIT_BASE", "HEAD"))
    if args.build:
        inputs = ("Sources/", "Tests/", "UITests/", "Packages/MoonPrism/Sources/", "MoonRabbit.xcodeproj/",
                  "Resources/", "Config/")
        build = "Packages/MoonPrism/Package.swift" in paths or any(p.startswith(inputs) for p in paths)
        print("yes" if build else "no")
        return
    tests = desktop_tests(paths)
    if args.test is not None:
        if args.test not in tests:
            sys.exit("No matching desktop test. Choose one affected method from make desktop-plan.")
        print(f"MoonRabbitUITests/TerminalAccessibilityAuditTests/{args.test}()")
        return
    if not tests:
        print("No matching desktop tests. Full integration runs in CI.")
    for test, files in sorted(tests.items()):
        print(f"{test}  ({', '.join(files)})")


if __name__ == "__main__":
    try:
        main()
    except (OSError, subprocess.CalledProcessError) as error:
        sys.exit(f"Cannot determine changed files: {error}")
