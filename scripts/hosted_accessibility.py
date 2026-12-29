# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Run only reviewed, hidden AppKit tests and check every result."""

import argparse
import json
import os
from pathlib import Path
import platform
import plistlib
import subprocess
from tempfile import TemporaryDirectory
from uuid import NAMESPACE_URL, uuid5

from check_test_results import read_report, test_cases, verify_batch
from partition_tests import checked_tests, discovered_tests, host_batches


HOSTED_SUITE = "MoonRabbitTests/TerminalHostedAccessibilityTests"
# Discovery lists a parameterized method once. Each ordering needs its own result.
EXPORT_CASES = {
    f"{HOSTED_SUITE}/hostedExportCancellationLeavesTheOtherRevisionAlone(cancel:)": ("0", "1"),
    f"{HOSTED_SUITE}/hostedExportFailureKeepsItsWindowAndRevision(failureFirst:)": ("false", "true"),
    f"{HOSTED_SUITE}/hostedExportKeepsEachWindowsSnapshot(reverseWrites:)": ("false", "true"),
    f"{HOSTED_SUITE}/hostedExportToSameFileKeepsLastAcceptanceAfterPaneClose()": (),
    f"{HOSTED_SUITE}/hostedExportTwoFailuresKeepSeparateRetrySnapshots()": (),
    f"{HOSTED_SUITE}/hostedExportWritesHistoryWithUnmodifiedCompletions(sameFile:)": ("false", "true"),
}
# Other methods in TerminalWindowTests present windows or interact with the desktop.
# Keep these identifiers explicit. A missing test must fail the run.
HIDDEN_WINDOW_TESTS = (
    "aBusyMainQueueBoundsCompleteReportsAndPreservesKittyFragments()",
    "aClosedWindowCannotReattachALateSearch()",
    "aDeniedTerminalReportNeverPromptsOrPosts()",
    "aForegroundTerminalReportDoesNotReplayInTheBackground()",
    "aFullFindQueueGivesAccessibleFeedback()",
    "aKeyDuringOrAfterDismissingFindStaysInTheChild(dismiss:)",
    "aLateSearchCannotFollowAReplacedSession()",
    "aLaterActionOwnsTheTerminalDuringFind(_:)",
    "aLayoutBreakAloneAndAnUnknownTypeDoNotReplaceTheServicePasteboard()",
    "aNaturalExitConsumesThePanesOnlyLaunch(_:)",
    "aQueuedReleaseRetryKeepsProtectionIfTerminalFocusReturnsFirst()",
    "aRepeatedUnreadBellOnlyRequestsDockAttentionOnce()",
    "aTerminalReportCanOutliveTheEmittingShell()",
    "accessibilityFollowsInPlaceRedrawsAndReturnsToThePrompt()",
    "accessibilityLocatesBidirectionalTextInVisualOrder()",
    "accessibilityMapsWrappedTextToScreenCells()",
    "accessibilityMasksConcealedTerminalText()",
    "accessibilityReflectsScrollbackAndAlternateScreenChanges()",
    "accessibilityReportsNativeBlockSelectionAsSeparateRanges()",
    "accessibilityTracksEditsBesideAWideCharacterAfterWrapping()",
    "activityEnablesReadingAndSharingMenus()",
    "agentWaitChecksFinalOutputBeforeReportingShellExit()",
    "agentWaitKeepsTheFirstMatchAcrossARedraw()",
    "answersTheProgramStatusProbeBeforeShowingNeedsInput()",
    "backgroundReportsIgnoreDuplicatesAndQueuedDeliveryAfterClose()",
    "blankTitlesKeepSamplingEvenWhenTheFolderLabelIsUnchanged()",
    "blockedReportImmediatelyAfterThePromptStillNeedsInput()",
    "changingFindOptionsKeepsTheQueryAndBothShellsIntact(_:query:match:)",
    "characterShortcutsRequireANonPrintingModifier()",
    "checkForUpdatesIsUnavailableWithoutAFeed(feed:)",
    "clearScrollbackLeavesAlternateAndHiddenNormalContentIntact()",
    "clearScrollbackRechecksTheDisplayedBufferAfterValidation()",
    "clearingATitlePublishesOnlyTheFinalTitleAndFolder()",
    "clearingScrollbackPreservesLiveRowsAndResumesFollowingOutput()",
    "clearsAJobThatExitsBeforeTheMainActorReceivesItsBlockedReport()",
    "clipboardReadUsesTheForegroundSnapshotFromPreparation()",
    "clipboardRequestCapturesContextBeforeMainActorDelivery()",
    "closeImmediatelyHidesBothAttentionEpisodes(_:)",
    "closeStopsDirectoryReportsAndStillDeliversTheChildExit()",
    "closeStopsLaunchFailureCallbacks()",
    "closedSessionIgnoresScrollerPreferenceChanges()",
    "closingABellPaneClearsItsIndicatorAfterTheChildExits()",
    "closingARunningSessionTwiceDeliversOneExit(_:)",
    "closingBeforeAuthorizationCancelsOnlyTheAcceptedReports()",
    "closingBeforeLaunchPermanentlyDisablesLaunch(_:)",
    "closingBeforeTheTitleTurnDiscardsPendingPresentation()",
    "confirmedFallbackRefreshesThePickerOnceAndNeverReplacesALaterDirectory()",
    "copyCannotBorrowAnotherDocumentAfterClose()",
    "copyIncludesTheFullSelectionOutsideTheViewport()",
    "copyRechecksTheBlockEvenWhenCountingIsPaused()",
    "copyWritesTheCurrentSpellingOncePerDispatch()",
    "creatingAttentionLeavesTheSessionsReceiverInstalled()",
    "defaultBellCoalescesABurstWithoutFlashing()",
    "delayedChildKeepsOneWatchAndCountsEveryAttempt()",
    "delayedInputRequiresAnObservableGroupLeader()",
    "delayedInputSharesAWatchOnlyWhilePending()",
    "deniedAndFailedReportsReleaseTheirSlots(denied:)",
    "departingForegroundJobCannotLeaveAttentionForTheNextJob()",
    "drainingShellStillRequiresCloseConfirmation()",
    "editingFindReplacesObsoleteWorkAndNavigation()",
    "explicitEmojiAndTextVariantsKeepTheirOriginalCellsAndScalars()",
    "failedBackgroundReleaseMakesOnlyOneDeferredAttempt()",
    "failedBackgroundReleaseRetriesWithoutAnotherFocusEvent()",
    "failedLaunchConsumesTheOnlyLaunchWithoutReportingAnExit()",
    "finalDrainFollowsTheBlockedReadAndPreservesExitStatus(expire:)",
    "finalDrainReadsPendingBytesAndStopsAtAnIdleDescriptor()",
    "finalFileCheckCannotSubstituteAnotherTarget(matches:)",
    "findFeedbackKeepsTheQuerySelectedForReplacement()",
    "findFitsTheActivePaneAtMinimumWindowWidth(split:)",
    "findKeepsEveryDirectionInOrder()",
    "findKeepsTypedQueriesLiteralWhenFocusLeaves()",
    "findLeavesIntakeAndRepliesAvailable()",
    "findMenuTogglesSearchOptions()",
    "findRemainsVisibleAsTheDividerMoves(direction:primary:)",
    "findTakesTwoStepsThroughOneCellWithoutSplittingTheAccessibleSelection()",
    "focusAndExitSupersedePendingTitles()",
    "focusEdgeSurvivesRoundingOfADeepColorBackground()",
    "focusingASplitUsesItsEffectiveColorEvenWhenItsBackingLayerIsClear()",
    "focusingOneSplitPaneClearsOnlyItsOwnUnreadBell()",
    "fontMenuDelegateDoesNotRewriteAnUnrelatedMenu()",
    "foregroundBellIsDeliveredWithoutMarkingTheViewedPane()",
    "foregroundJobChangeInvalidatesPreparedFileInsertion()",
    "genericProgramNeedsInputClearsOnExit()",
    "growingShortPanesNeverShrinksTheFindViewport()",
    "historyDispatchRechecksCapabilityAfterMenuValidation()",
    "historyMenuPreservesPlainOutputAndSelection()",
    "hostCallbackStackDepthStaysBounded(callback:)",
    "hostedPaneReservesTheMinimumFindViewport()",
    "identicalCursorBytesOnlyAcknowledgeWhenCommittedAsText(committed:)",
    "inactiveDirectoryReportSamplesOnlyTheReportingPane()",
    "inactiveSplitPresentationAppearsWhenFocused()",
    "invalidSavedFontsFallbackAndCannotBeSelected(invalidFamily:)",
    "kittyAssembliesWithTheSameIDStayIndependentAcrossSplitPanes()",
    "lastFailedCommandFindsNewestFailureAfterWindowReflow()",
    "lateCodexTitleDoesNotMarkAReplacementTurn()",
    "legacyBellCoalescesABurstWithoutFlashing()",
    "livePrismClipboardCarriesOnlyVisibleText()",
    "livePrismCompositionCancelsWhenThePaneLosesFocus()",
    "livePrismCompositionLeavesDisplayAndSelectionAloneUntilCommit()",
    "livePrismControlKeysPreserveTheControlByte()",
    "livePrismCopyRecordsTheExitedDocumentAndRejectsClose()",
    "livePrismCopyRejectsAClosedDocumentWithoutARecorder()",
    "livePrismCursorKeysAndModifiedInputFollowTerminalMode()",
    "livePrismDelayedSelectionCanResolveTheCurrentWindow()",
    "livePrismDiscardsPendingInputWhenTheChildExits()",
    "livePrismDiscontiguousSelectionMatchesMenuCopy()",
    "livePrismDoesNotSubstituteLaterCellContentsOnCopy()",
    "livePrismDrawsVisibleCursorAndAccessibleText()",
    "livePrismEscapeCancelsACompositionBeforeTyping()",
    "livePrismKeepsCommandsAndCutOutOfThePTY()",
    "livePrismKeepsUnicodeSeparatorsInsidePhysicalCells()",
    "livePrismMeasuredGridReportsOnlyChangedSizes()",
    "livePrismPasteMenuEnablesOnlyForTextAndAnInputTarget()",
    "livePrismPasteRechecksFocusAtDispatch()",
    "livePrismPreservesStylesAcrossRuns()",
    "livePrismProjectsReadableColorCombinations()",
    "livePrismRendersTextUnderTheSameGridAsTheCursor()",
    "livePrismSeparatesLeftMetaAndRightOptionText()",
    "livePrismViewIsReadableAndAcceptsRealKeystrokes()",
    "livePrismViewportKeepsTheLastCellInView()",
    "livePrismWheelAndShiftPagesMoveHistoryWithoutTyping()",
    "liveThemeChangePreservesTheExistingChildGrid()",
    "longPickerLabelsLeaveRoomForSplitPositionAndStatus(width:)",
    "losingTheFieldCannotInstallFeedbackOrMoveTheChild(returnToField:)",
    "narrowPanesGiveFindRoomBeforeRestoringTheUsualInsets()",
    "nativeServicesReceivesTheSameTextAsCopy(soft:literal:)",
    "newResultBadgeExposesItsMarkInEveryTheme(_:)",
    "onlyAConfirmedLiveChildCanSupplyTheCurrentDirectory()",
    "onlyChangedActiveBackgroundsInvalidateTheDivider()",
    "onlyTheSoftWrapDisappearsBesideALiteralSeparator()",
    "optionKeysKeepMetaLayoutTextAndWordEditing()",
    "optionMetaMenuTogglesAndTracksOnlyTheFocusedPane()",
    "optionMetaMenuWorksWithAnInjectedTerminalSession()",
    "ordinaryCopyDistinguishesTheWrapGapFromASpace(columns:literal:)",
    "ordinaryCopyRejectsASelectionLostAfterValidation()",
    "ordinaryLinksKeepTheDefaultRoute()",
    "oscObserversReceiveTheirOwnBoundedPrefixWithoutChangingOrder()",
    "oversizedKittyFrameSuppressesItsMatchingCompletionAndRecovers(mainline:)",
    "pairingUsesAFixedExecutableAndPreservesLiteralFolderArguments()",
    "paneReceiverGetsTitleStatusAndEachInputInOrder()",
    "paneShowsDrainUncertaintyAlongsideTheExitStatus()",
    "parentPromptMarkerClearsTheExitedChildsLastReport()",
    "pendingTitleRespectsProgramBoundaries(boundary:needsInput:)",
    "pollingAnExitedJobPreservesTheNextJobsActionTitle()",
    "prismAccessibilityHandlesMultipleRangesAndRejectsUnknownPositions()",
    "prismAccessibilityLineAndSelectionUseTheSameJoinedText()",
    "prismAccessibilityLocatesTextOnTheOtherSideOfASoftWrap()",
    "prismAccessibilityStyleAndRTFUseTheSameLogicalRange()",
    "prismAnswersTheAgentAndClearsAttentionAtThePrompt()",
    "prismAnswersTwiceBeforeTheNextDraw()",
    "prismAttentionExpiresAnExitedJobAndAcknowledgesRealInput()",
    "prismBoundsTheEncodedClipboardFrame()",
    "prismBracketsPasteAndRejectsControlTextAndStaleDeliveries()",
    "prismCloseDiscardsQueuedResetAndLaterReports()",
    "prismCloseEscalatesAgainstTheSameChildAndReapsItOnce()",
    "prismCloseStopsTheUnwrittenTailOfAStalledPaste()",
    "prismCoalescesOnlyConsecutiveBellsAcrossReadBoundaries()",
    "prismDeliversDropsOnlyToTheOriginalRecipient()",
    "prismDeliversEveryTitleBeforeExitAcrossMainTurns()",
    "prismDeliversResetBetweenQueuedReportsOnTheMainActor()",
    "prismDetectsOnlyExplicitVisiblePaths()",
    "prismDoesNotOfferTheTailOfAURLAsALocalPath()",
    "prismDrainsWhileTheWindowIsBusy()",
    "prismEditsInVimAndReturnsToTheOriginalPage()",
    "prismEncodesCursorKeysAtAdmission()",
    "prismEvidenceChecksThePresentationAgainAfterSelectionCallbacks()",
    "prismEvidenceDoesNotRetainAClosedSource()",
    "prismEvidenceExpiresBeforeAndAfterAnIdenticalRepaint()",
    "prismEvidenceRevealsTheOriginalDisjointRanges()",
    "prismEvidenceStaysExpiredAfterScrollAndResizeRoundTrips()",
    "prismFailedLaunchEndsOnce()",
    "prismFindCountsNonoverlappingMatchesFromTheBeginning()",
    "prismFindDistinguishesOccurrencesInsideTheSameGrapheme()",
    "prismFindFieldNavigatesAndDismissesWithoutTerminalInput()",
    "prismFindFitsTheShortestSplit()",
    "prismFindMapsWideWrapsAndHardBreaksToTheViewport()",
    "prismFindMarginGapSelectsACellWithoutCopyingLayout(literal:)",
    "prismFindReachesHistoryAndReturnsInputToTheSameChild()",
    "prismFindRebasesItsOccurrenceWhenHistoryLeavesThePage()",
    "prismFindSkipsTallerOccurrencesOnBothSidesOfAVisibleMatch()",
    "prismKeepsReportsAcrossPageChangesAndResultsAcrossPrompts()",
    "prismKeepsTheForegroundGroupAtOutputReceipt()",
    "prismLaunchReportsTheFallbackEvenWhenTheProgramExits127()",
    "prismNeverPassesAnUnrelatedDescriptorToTheShell()",
    "prismOrdersAKeyBetweenRepliesAcrossResize()",
    "prismOutputCanStopDuringForegroundSampling()",
    "prismOutputKeepsReaderStackDepthBounded()",
    "prismPublishesTitleBeforeAttentionAndStopsAfterClose()",
    "prismReadsSoftWrapsFromTheActivePage()",
    "prismRefusedInputAndAReplyPreserveThePendingRecipient()",
    "prismRejectsFileMetadataAndConcealedLabels()",
    "prismRejectsMissingProgramsAndEmbeddedNULBeforeRunningAShell()",
    "prismRejectsOnlyTokensTouchingAClippedEdge()",
    "prismReplaysWheelRoutingBeforeTheNextFrame()",
    "prismRepliesInOrderAndDrainsFinalOutput()",
    "prismResetClearsBothReportsAndTheBadgeBeforeMoreOutput()",
    "prismResizeChangesTheActualChildAndItsNextReply()",
    "prismResizeKeepsTheTextUnderTheReaderWhileTheChildRuns()",
    "prismRunsInteractiveZshWithoutUserConfiguration()",
    "prismSamplesNewPasteControlsBeforeAdmittingThePayload()",
    "prismScrollbackAndSelectionSurviveAnExitedChild()",
    "prismSharedInsertionDeliversBracketedTextOnly()",
    "prismSharedInsertionRechecksFocusAndPolicy()",
    "prismSharedInsertionRefusesShellAndUnbracketedJobs(shell:)",
    "prismSharedInsertionRefusesToQueueBehindEarlierInput()",
    "prismSharedInsertionRejectsReplacedJob()",
    "prismSharedInsertionRequiresTheLiveViewport()",
    "prismShellFeedbackAndCleanup()",
    "prismSplitRechecksTheRecipientBeforeDeliveringInput()",
    "prismTTYDeliveryThroughTheFirstResponder()",
    "prismTrackpadDiscardsFractionsBetweenGestures()",
    "prismTrackpadRefusalLeavesPendingFindIntact()",
    "prismTrackpadRefusalSpendsOnlyWholeLines()",
    "prismTrackpadReplaysMomentumBeforeTheNextFrame()",
    "prismTrackpadReportsOnTheLastPointOfEachRow()",
    "prismViewReadingUsesLogicalTextAndUTF16Ranges()",
    "prismWaitsForPromisedFilesBeforePasting()",
    "prismWebAddressRequiresAnIntactVisibleToken()",
    "prismWheelKeepsLocalHistoryWhenReportingIsOff()",
    "prismWheelReachesTheAlternatePage()",
    "processGroupProbeWithoutAnOpenPtyReturnsNoGroup()",
    "progressAndMalformedReportsDoNotPost()",
    "projectsThePaneIndicatorFromOneAttentionSnapshot()",
    "promptMenuItemsMoveBetweenMarkedRows()",
    "queuedBackgroundReportsMatchTheColorCommittedByTheRenderer()",
    "readingClipboardCallbackKeepsStackDepthStable(reinstall:)",
    "recipientInvalidationPrecedesAttentionAndPreservesItsRefreshDecision()",
    "releasingProgramAttentionCancelsItsPendingPoll()",
    "reopeningFindKeepsTheExactExpressionAndReportsTheMiss()",
    "repeatedInputImmediatelyInvalidatesEachRecipientWithoutStatus()",
    "repeatedOneCellSymbolsKeepEveryRowInsideTheViewport()",
    "replacingTheReceiverReleasesItOutsideTheParserLock()",
    "reportsCodexInputAndClearsWhenWorkResumes()",
    "resizeMenuStopsAtEachLimitAndRejectsStaleActions(_:)",
    "resizeStopsAtEachShortSplitLimit(available:)",
    "retainedCommandsUseTheLocalDocumentWhileRecordingIsPaused()",
    "retainedFindRespectsLiteralSelectionAndUnsuccessfulSearches()",
    "retainedFindReturnsKeyboardFocusToTheDocument()",
    "retainedFindWrapsInBothDirectionsWithoutSharingAQuery()",
    "retainedSearchFeedbackFitsAndAnnouncesAtMinimumWidth()",
    "retainedTextCanScrollToTheLastMatch()",
    "retainedWindowKeepsExactTextAndCopiesOnlyItsSelection()",
    "retainedWrapKeepsTheScrolledRow(hasDistantSelection:)",
    "retainedWrapReflowsOnResize()",
    "retainedWrapShortcutKeepsTheActiveResponder()",
    "retainedWrappingIsLocalAndKeepsFindAndCopy()",
    "samplesForegroundForEachReportThatCanUseIt(report:state:expectedSamples:)",
    "saturatedPaneLeavesAnotherPaneAndNeedsInputIndependent()",
    "secureKeyboardEntryCanBeRevokedWhileTheAppIsInTheBackground()",
    "secureKeyboardEntryReleasesForFindAndResumesWhenEscapeFocusesTheTerminal()",
    "secureKeyboardEntryRetriesFailuresWithoutRecordingAnUnheldAcquisition()",
    "selectingAFontUpdatesBothRunningPTYGridsWithinTheSameWindow()",
    "servicesPreserveStylesAcrossALayoutBreak()",
    "sessionEventsUpdateOnlyTheirNativeWindowPresentation()",
    "sharingPreviewRetainsContrast()",
    "shellOwnershipSurvivesDescriptorDuplicationFailure()",
    "shellReceivesParentLocaleAndAgentSocketWithLocalTerminalCapabilities()",
    "splitEdgeFollowsTheFocusedPaneAndCurrentTheme()",
    "splitFocusRemainsVisibleOnProgramBackgrounds(name:direction:)",
    "stackedSplitAccentFollowsKeyboardFocus()",
    "staleReportsStayBoundedAcrossViewAndClose(closing:)",
    "startupConsumesQueuedFolderRequestsOnce()",
    "startupRoutesBothTerminalsToTheApplicationCopyActivity()",
    "suspendedReportsKeepTheFirstEightUntilPostingCompletes(reverse:)",
    "tabBadgesRenderTheSameMarksInEveryTheme(_:)",
    "tabMenuRetargetsOneRenameItemWithoutRevealingHiddenWindows()",
    "terminalAttentionSamplesTheAppsActualActivation()",
    "terminalLaunchReleasesAcquiredDescriptorsOnDuplicationFailure()",
    "terminalPanesApplyTheSystemScrollerStyle()",
    "terminalReportFromAClosingPaneIsWithdrawnIfPostingFinishesLate(quitting:)",
    "themeMenuInvalidatesTheTitlebarOverAFixedProgramBackground()",
    "themeMenuRepaintsReversedBackgroundWithAShellOverride()",
    "themeMenuRestoresItsSelectionAndPaletteAcrossLaunches()",
    "titleAttentionUsesTheStatusCallbackAfterPublishingTheTitle()",
    "titleBurstsReachThePaneBeforeOneNativePresentation()",
    "unusableDirectoryReportCannotFallBackToALocalDirectory(report:)",
    "usableDirectoryReportsKeepTheDefaultRoute(report:)",
    "useSelectionForFindTakesTextFromTheFocusedPane()",
    "visibleMenuCommandsExposeTheirLabelAndRole()",
    "windowMenuResizesEitherPaneWithoutDragging(_:style:)",
)
WINDOW_METHODS = ["MoonRabbitTests/TerminalWindowTests/" + name for name in HIDDEN_WINDOW_TESTS]


def selected_tests(enumeration):
    discovered = discovered_tests(enumeration)
    hosted = [name for name in discovered if name.startswith(HOSTED_SUITE + "/")]
    missing = set(WINDOW_METHODS).union(EXPORT_CASES).difference(discovered)
    if missing:
        raise ValueError(f"Missing hidden tests {sorted(missing)}")
    return checked_tests(hosted + WINDOW_METHODS)


def require_agent(info, identifier):
    if info.get("CFBundleIdentifier") != identifier or info.get("LSBackgroundOnly") is not True:
        raise ValueError("Expected the isolated background-only Moon Rabbit test host.")


def require_test_host(products, identifier):
    # LSBackgroundOnly alone doesn't suppress the app delegate's normal startup.
    specs = list(products.glob("MoonRabbit_*.xctestrun"))
    if len(specs) != 1:
        raise ValueError("Expected one Moon Rabbit test run in the hosted build.")
    spec = plistlib.loads(specs[0].read_bytes())
    if set(spec) - {"__xctestrun_metadata__"} != {"MoonRabbitTests"}:
        raise ValueError("Expected only MoonRabbitTests in the hosted build.")
    target = spec["MoonRabbitTests"]
    if (
        target.get("TestHostBundleIdentifier") != identifier
        or target.get("TestHostPath") != "__TESTROOT__/Debug/Moon Rabbit.app"
        or target.get("TestBundlePath") != "__TESTHOST__/Contents/PlugIns/MoonRabbitTests.xctest"
        or target.get("EnvironmentVariables", {}).get("MOON_RABBIT_TEST_HOST") != "1"
        or os.environ.get("TEST_RUNNER_MOON_RABBIT_TEST_HOST", "1") != "1"
    ):
        raise ValueError("Expected the isolated Debug host with MOON_RABBIT_TEST_HOST=1.")


def verify_results(batch, report):
    issues = verify_batch(batch, report)
    for test, node in test_cases(report["testNodes"]):
        if test not in EXPORT_CASES:
            continue
        cases = sorted(
            (child["name"], child["result"])
            for child in node.get("children", []) if child["nodeType"] == "Arguments"
        )
        expected = [(name, "Passed") for name in EXPORT_CASES[test]]
        if cases != expected:
            issues.append(f"{test}: expected {expected}, recorded {cases}")
    if issues:
        raise ValueError("\n".join(issues))


def run(directory, derived=Path(".build/HostedAccessibility")):
    # Give each checkout its own agent, separate from the running Debug app.
    identifier = "local.moonrabbit.hosted-" + uuid5(NAMESPACE_URL, Path.cwd().as_uri()).hex
    build = [
        "xcodebuild", "-project", "MoonRabbit.xcodeproj", "-scheme", "MoonRabbit",
        "-configuration", "Debug", "-destination", f"platform=macOS,arch={platform.machine()}",
        "-parallel-testing-enabled", "NO", "-derivedDataPath", derived,
        "-clonedSourcePackagesDirPath", ".build/SourcePackages", "-disableAutomaticPackageResolution",
        "-enableCodeCoverage", "NO", "ONLY_ACTIVE_ARCH=YES", "CODE_SIGN_IDENTITY=-",
        "CODE_SIGN_STYLE=Manual", "INFOPLIST_KEY_LSBackgroundOnly=YES",
        f"MOON_RABBIT_DEBUG_BUNDLE_ID={identifier}",
    ]
    subprocess.run([*build, "build-for-testing"], check=True)
    products = derived / "Build/Products"
    info = products / "Debug/Moon Rabbit.app/Contents/Info.plist"
    require_agent(plistlib.loads(info.read_bytes()), identifier)
    require_test_host(products, identifier)
    # Keep the same scheme for native macOS. A standalone run spec also matches
    # Catalyst and DriverKit on this host.
    return run_batches(build, directory)


def run_batches(build, directory):
    # Xcode 27.3 omitted parameterized methods when given their exact identifiers
    # during enumeration. Discover the scheme, then filter every execution.
    listing = directory / "tests.json"
    subprocess.run([
        *build, "-enumerate-tests", "-test-enumeration-style", "flat",
        "-test-enumeration-format", "json", "-test-enumeration-output-path", listing,
        "test-without-building",
    ], check=True)
    tests = selected_tests(json.loads(listing.read_text(encoding="utf-8")))
    for index, batch in enumerate(host_batches(tests)):
        result = directory / f"tests-{index}.xcresult"
        filters = [f"-only-testing:{name}" for name in batch]
        subprocess.run(
            [*build, *filters, "-resultBundlePath", result, "test-without-building"], check=True
        )
        verify_results(batch, read_report(result))
    return len(tests)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--validate-discovery", type=Path, help="Check a CI test list without launching Xcode")
    listing = parser.parse_args().validate_discovery
    if listing:
        selected_tests(json.loads(listing.read_text(encoding="utf-8")))
    else:
        with TemporaryDirectory(prefix="hosted-", dir=".build") as scratch:
            count = run(Path(scratch))
        print(f"Verified {count} hidden test methods.")
