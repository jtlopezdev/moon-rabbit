# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Plan local builds and individual foreground audits without starting Xcode."""

import argparse
import os
import subprocess
import sys


# Only the listed UI boundaries and the audit's own file qualify. Shared
# fixtures, policy, engine and transport changes get full integration in CI.
# Each entry names one real keyboard, pointer or accessibility interaction.
AUDITS = {
    "Accessibility": {
        "testTerminalWindowBeforeAndAfterSplit": (
            "TerminalWindow", "TerminalWindowChrome", "TerminalWindowPresentation",
            "TerminalWindowController", "TerminalPaneResize", "Prism/TerminalFindControls",
        ),
        "testJumpToWaitingTerminalFromFind": ("TerminalAttentionNavigation", "Prism/PrismFind"),
        "testTabWithNeedsInputBadge": ("TerminalTabBadge",),
        "testTerminalCommandsWithTheAboutPanelKey": (
            "AboutMoonRabbit", "TerminalFocusedCommands", "TerminalWindowSelection",
        ),
        "testMixedFileDrag": ("TerminalFilePromises", "Prism/TerminalDropItems"),
        "testSwitchPaneRestoresFocusOnEscapeAndRoutesReturnToTheExactPane": (
            "TerminalPanePicker", "TerminalPanePickerRouting",
        ),
        "testSwitchPaneAccessibility": ("TerminalPanePicker", "TerminalPanePickerCell"),
    },
    "Clipboard": {
        "testCancelClipboardRequestsWithEscapeAndReturn": ("Prism/PrismClipboard", "TerminalAlert"),
    },
    "Codex": {
        "testCheckARecordedCommandAndAskAboutOneRow": ("Codex/CodexPairCommand", "TerminalDraftCheck"),
    },
    "CopyActivity": {
        "testCopyActivityControlsAndKeyboardFocus": ("TerminalCopyActivity", "TerminalApplicationMenu"),
        "testCopyAtTheMarginPreservesTheLastWriteAcrossAnEmptySelection": (
            "Prism/TerminalSelectionCopy", "TerminalSelectionMenu",
        ),
    },
    "Draft": {
        "testPairedDraftAfterRedrawReturnsToTheInvokingPane": (
            "TerminalDraftPairing", "TerminalDraftPanel", "TerminalDraftBar",
        ),
    },
    "DraftChoice": {
        "testTabFromTheQuestionCanInspectTheExactAndQueuedPrompts": (
            "SharedPromptPreview", "TerminalDraftKeyboard",
        ),
        "testReviewAndInsertWithKeyboardLeaveSubmissionToTheCLI": (
            "TerminalDraftReview", "TerminalDraftKeyboard", "TerminalInsertionMenu",
        ),
        "testChoosingAPaneInsideTheDraftKeepsTheQuestion": ("TerminalDraftMenu", "SharedDraftActions"),
    },
    "Engine": {
        "testEngineActivitySnapshotAndRecordingControls": ("TerminalActivityPanel",),
        "testKeptSelectionAndVisibleTextPreserveFocusAndClipboard": (
            "TerminalReadingCommands", "TerminalReadingWindow", "TerminalReadingWindows",
            "TerminalReadingViews", "TerminalReadingWrap",
        ),
    },
    "Export": {
        "testEscapeFromReplacePreservesTheExistingExport": ("TerminalScrollbackExport",),
        "testReplaceSavesTheReviewedScrollback": ("TerminalScrollbackExport",),
    },
    "FileInsertion": {
        "testInsertFilePathsWithoutDragging": ("TerminalFilePicker",),
    },
    "FileLink": {
        "testEscapeAndReturnCancelOpeningALocalFile": ("Prism/PrismLinks",),
        "testScrollAndCancelALongFileDestinationFromTheKeyboard": ("Prism/PrismLinks", "Prism/TerminalTextLabel"),
    },
    "Keyboard": {
        "testFindSwitchCloseAndReturnToLive": (
            "Prism/PrismFind", "Prism/TerminalFindControls", "TerminalWindowFocus", "TerminalMainMenu",
        ),
        "testJumpToWaitingTabClearsItsBadgeAfterAcknowledgement": (
            "TerminalAttentionNavigation", "TerminalTabBadge",
        ),
        "testEscapeAndReleaseOutsideClosePreserveWaitingInput": ("TerminalCloseConfirmation",),
    },
    "PaneClick": {
        "testClickingSplitPaneSendsTypingOnlyToThatPane": ("TerminalPane", "TerminalWindowFocus"),
        "testClickingSplitPaneWhileAboutIsKey": ("AboutMoonRabbit", "TerminalWindowFocus"),
    },
    "Sharing": {
        "testAskFromKeptTextPreservesSearchAndTheNextKey": ("TerminalKeptQuestion", "TerminalAskButton"),
        "testSharedSelectionQuestionCopyAndReveal": (
            "TerminalSelectionSharing", "TerminalSharingCommands", "TerminalSharingSidebar",
            "SharedSelectionLayout", "SharedSelectionStyle", "TerminalCitation",
        ),
    },
    "TabRename": {
        "testRenameSheetReturnsToTheTerminalAfterEscapeAndReturn": ("TerminalTabRename",),
        "testRightClickRenamesOnlyTheClickedBackgroundTab": ("TerminalTabRename", "TerminalMenus"),
    },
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
    for area, cases in AUDITS.items():
        fixture = f"UITests/Terminal{area}AuditTests.swift"
        for test, sources in cases.items():
            inputs = {f"Sources/{name}.swift" for name in sources}
            matches = paths & (inputs | {fixture})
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
