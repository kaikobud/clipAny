# clipAny: Traceability Matrix

Stage 2 (architect), attempt 1, 2026-11-14. It links `docs/01-requirements.md` → `docs/03-tasks.md` → tests.

- **Test names** are the planned names from each task's Definition of Done. The executor replaces them with the real names if they differ, and updates **Status**.
- **Status values:** `Planned` → `In progress` → `Done` (all named tests green) → `Verified` (Gate passed).

## 1. Functional requirements (F-01 … F-68)

| F-ID | Feature | Priority | T-IDs | Test names (planned) | Status |
|---|---|---|---|---|---|
| F-01 | Menu bar app & clipboard monitoring | P0 | T-004, T-017, T-021, T-034, T-036, T-038 | `ClipboardMonitorTests.testRecordsNewCopyAfterOneInterval` (T-021 ✔), `ClipboardMonitorTests.testTwoCopies300msApartAt200msInterval` (T-021 ✔), `CaptureIntegrationTests.testCopyToOnDiskStoreEndToEnd` (T-021 ✔), `StatusItemControllerTests.testCreatesExactlyOneStatusItem`, `LaunchUITests.testAppLaunchesWithoutDockIconAndOneStatusItem` (T-004, exists), `AppLaunchTests.testActivationPolicyIsAccessory` (T-004 ✔), `InfoPlistTests.testLSUIElementIsTrue` (T-004 ✔), `PasteboardServiceTests.testSnapshotReadsAllTypesOfAllItems` (T-017 ✔), `EndToEndUITests.testCopyAppearsInPopupWithin1s`, `AdvancedSettingsModelTests.testCheckIntervalClamped`, `SettingsClampingTests.testCheckIntervalClampedTo100Through2000` (T-011 ✔) | In progress |
| F-02 | Plain-text capture | P0 | T-019, T-020 | `ClipBuilderTests.testPlainTextItem` (T-020 ✔), `CaptureFilterTests.testEmptyAndWhitespaceTextIgnored` (T-019 ✔, EC-17) | In progress |
| F-03 | Rich-text capture (RTF/HTML) | P0 | T-010, T-014, T-020, T-026 | `ClipBuilderTests.testRTFKeepsRTFAndPlain` (T-020 ✔), `ClipBuilderTests.testHTMLTitleFromPlainText` (T-020 ✔), `ClipBuilderTests.testPureRTFDerivesPlainTitle` (T-020 ✔), `HistoryStoreContentTests.testContentLoadsLazilyNotInSummaries` (T-014 ✔), `ClipContentTests.testPlainTextDerivedFromRTF` (T-010 ✔), `ClipContentTests.testPlainTextFromHTMLWithoutNetwork` (T-010 ✔, EC-04), `PasterTests.testPasteKeepsRichText` (T-026 ✔, paste side) | In progress |
| F-04 | Image capture | P0 | T-014, T-020, T-033 | `ClipBuilderTests.testImageItemHasThumbnailAndPixelSize` (T-020 ✔), `ClipBuilderTests.testHEICImageKeepsOriginalBytes` (T-020 ✔), `HistoryStoreContentTests.testLargeRepresentationStoredAsBlob` (T-014 ✔), `RowModelTests.testImageRowUsesThumbnail` | In progress |
| F-05 | File-URL capture | P0 | T-014, T-020, T-026, T-084 | `ClipBuilderTests.testThreeFilesOneItemTitlePlusTwo` (T-020 ✔), `HistoryStoreContentTests.testMultiFileRepresentationsKeepItemIndex` (T-014 ✔), `PasterTests.testPastePlainKeepsFileURLs` (T-026 ✔), `PasterTests.testMissingFilesSkipped` | In progress |
| F-06 | Colours (HEX swatch P1 / native colour P2) | P1 / P2 | T-020, T-067, T-099 | `ClipBuilderTests.testHexTextSetsColorHex` (T-020 ✔, detection), `HexSwatchTests.testSwatchShownForHexWhenOn`, `HexSwatchTests.testNoSwatchWhenOff`, `ClipBuilderTests.testNSColorPasteboardCreatesColorItemWithHexTitle`, `RowModelTests.testColorItemShowsSwatch` | In progress |
| F-07 | Saved content-type filter | P1 | T-045 | `CaptureFilterTests.testImagesUncheckedSkipsScreenshot`, `CaptureFilterTests.testFilesUncheckedTextStillRecorded` | Planned |
| F-08 | Global popup hotkey | P0 | T-027, T-028, T-035, T-038, T-054, T-074 | `HotkeyServiceTests.testDefaultTogglePopupIsShiftCommandC` (T-027 ✔), `HotkeyServiceTests.testRebindingReplacesOldShortcut` (T-027 ✔), `ShortcutConflictDetectorTests.testDetectsSpotlightConflictByName` (T-028 ✔), `GeneralSettingsModelTests.testConflictMessageShownForConflictingShortcut`, `PopupCoordinatorTests.testHotkeyTogglesPopup`, `CyclingControllerTests.testPressAfterReleaseCloses`, `PopupOpenPerformanceTests.testPopupOpensUnder100msMedianWith1000Items` | In progress |
| F-09 | History cycling | P1 | T-054 | `CyclingControllerTests.testThreePressesSelectThird`, `CyclingControllerTests.testReleaseCommitsSelection`, `CyclingControllerTests.testReleaseCommitsPasteWhenAutoPaste`, `CyclingControllerTests.testPinKeyCNotTriggeredWhileCycling` | Planned |
| F-10 | "Paste previous item" hotkey | P2 | T-027, T-098 | `HotkeyServiceTests.testPastePreviousUnassignedByDefault` (T-027 ✔), `PastePreviousTests.testPastesSecondItemAndMakesItFirst`, `PastePreviousTests.testUnassignedDoesNothing` | In progress |
| F-11 | Popup position | P0 | T-031, T-038, T-055 | `PopupPlacementTests.testCursorTopLeftWithin20pt`, `PopupPlacementTests.testMenuBarIconBelowStatusItem`, `PopupPlacementTests.testWindowCentre`, `PopupPlacementTests.testScreenCentre`, `PopupPlacementTests.testLastPositionRestored`, `PopupControllerTests.testMovedPanelSavesLastOrigin` | Planned |
| F-12 | Display selection & clamping | P1 | T-031, T-055 | `PopupPlacementTests.testClampedNearRightEdgeStaysOnDisplay1`, `PopupPlacementTests.testScreenCentreActiveScreenFollowsMouse`, `PopupPlacementTests.testSpecificDisplayChoice`, `PopupPlacementTests.testDisconnectedDisplayFallsBackToActive` | Planned |
| F-13 | Open from menu bar icon | P0 | T-031, T-034, T-038 | `StatusItemControllerTests.testPrimaryClickOpensPopupWithAnchor`, `PopupPlacementTests.testMenuBarIconBelowStatusItem`, `PopupCoordinatorTests.testStatusClickOpensAnchoredPopup` | Planned |
| F-14 | Type-to-search | P0 | T-016, T-024, T-032, T-033 | `HistoryStorePinTests.testSearchDocumentsCapTextAt100k` (T-016 ✔, search documents), `ExactSearchEngineTests.testCaseInsensitiveSubstring` (T-024 ✔), `ExactSearchEngineTests.testMatchDeepInLongText` (T-024 ✔), `SearchIndexTests.testEmptyQueryReturnsAll` (T-024 ✔), `PopupViewModelTests.testTypingFiltersAndSelectsFirst`, `PopupViewModelTests.testClearingQueryRestoresList`, `PopupUITests.testTypeToSearchFiltersList` | In progress |
| F-15 | Search modes | P1 | T-024, T-048, T-049, T-050 | `ExactSearchEngineTests.testExactDoesNotFuzzyMatch` (T-024 ✔), `FuzzySearchEngineTests.testHloMatchesHelloWorld`, `RegexSearchEngineTests.testAnchoredPhonePattern`, `RegexSearchEngineTests.testInvalidPatternReturnsEmptyNoCrash`, `MixedSearchEngineTests.testExactStageShortCircuits`, `MixedSearchEngineTests.testRegexStageWhenExactAndFuzzyEmpty`, `MixedSearchEngineTests.testFuzzyStageWhenExactEmpty`, `PopupViewModelSearchTests.testModeSettingSelectsEngine` | In progress |
| F-16 | Highlight matches | P1 | T-052 | `HighlightStyleTests.testBoldAppliesOnlyToMatchedRange`, `HighlightStyleTests.testColourUsesYellowBackground`, `HighlightStyleTests.testItalicAndUnderline` | Planned |
| F-17 | Search-field behaviour | P1 | T-053 | `SearchFieldBehaviourTests.testControlWDeletesWord`, `SearchFieldBehaviourTests.testControlUClears`, `SearchFieldBehaviourTests.testDuringSearchVisibilityHidesFieldUntilTyping`, `SearchFieldBehaviourTests.testReturnDuringCompositionDoesNotSelect`, Manual: Japanese IME (AC4) | Planned |
| F-18 | OCR search in images | P1 | T-061 | `OCRServiceTests.testRecognizesQuarterlyReport`, `CaptureCoordinatorTests.testOCRTextSearchableWithin5s`, `PreviewModelTests.testCopyTextButtonPutsOCRTextOnPasteboard` | Planned |
| F-19 | List navigation | P0 | T-029, T-032, T-033 | `PopupViewModelTests.testDownTwiceSelectsThird`, `PopupViewModelTests.testUpFromFirstWrapsToLast`, `PopupViewModelTests.testPageDownMovesOnePage`, `LocalShortcutMatcherTests.testArrowAndEmacsNavigation` (T-029 ✔), `PopupViewModelTests.testFirstItemPreselectedOnOpen` | In progress |
| F-20 | Quick select ⌘1…⌘9 | P0 | T-029, T-032, T-033 | `LocalShortcutMatcherTests.testCommandDigitsQuickSelect` (T-029 ✔), `LocalShortcutMatcherTests.testOptionDigitPaste` (T-029 ✔), `PopupViewModelTests.testQuickSelectOutOfRangeDoesNothing`, `RowModelTests.testShortcutHintOnlyForFirstNine` | In progress |
| F-21 | Copy selected item | P0 | T-026, T-032, T-038 | `PasterTests.testCopyWritesPasteboardOnly` (T-026 ✔), `PopupViewModelTests.testReturnSelectsWithPrimaryGesture`, `PopupCoordinatorTests.testReturnCopiesClosesAndMovesToTop` | In progress |
| F-22 | Paste selected item | P0 | T-026, T-038, T-039, T-098 | `PasterTests.testPasteWhenTrustedPostsCommandV` (T-026 ✔), `PasterTests.testPasteWhenUntrustedCopiesAndReturnsNeedsAccessibility` (T-026 ✔), `PopupCoordinatorTests.testOptionReturnPastesWhenTrusted`, `AccessibilityPromptPolicyTests.testOptionReturnUntrustedShowsSheetAndCopiesWithoutPrompt`, `AccessibilityPromptPolicyTests.testGrantAccessClickPromptsExactlyOnce`, `AccessibilityPromptPolicyTests.testPastePreviousUntrustedShowsSheetNoPrompt` | In progress |
| F-23 | Paste without formatting | P0 | T-017, T-026, T-029, T-035 | `PasterTests.testPastePlainWritesOnlyPlainText` (T-026 ✔), `PasterTests.testPastePlainKeepsFileURLs` (T-026 ✔), `ActionResolverTests.testAlwaysPlainMakesPastePlain` (T-029 ✔), `PasteboardServiceTests.testPlainTextWriteKeepsFileURLs` (T-017 ✔, service side) | In progress |
| F-24 | Paste automatically | P0 | T-029, T-035, T-038, T-039 | `ActionResolverTests.testRoleSwapWhenAutoPasteOn` (T-029 ✔), `PopupCoordinatorTests.testAutoPasteSwapsRoles`, `AccessibilityPromptPolicyTests.testEnablingAutoPasteUntrustedShowsExplanationAndPrompts`, `AccessibilityPromptPolicyTests.testFreshInstallLaunchCopySelectDeleteNeverPrompts` | In progress |
| F-25 | Delete item | P0 | T-015, T-029, T-032, T-035 | `PopupViewModelTests.testDeleteSelectsNextItem`, `HistoryStoreDeleteTests.testDeleteRemovesItemAndRepresentations` (T-015 ✔), `LocalShortcutMatcherTests.testReboundDeleteCommandBackspace` (T-029 ✔) | In progress |
| F-26 | Pin / unpin | P0 | T-016, T-029, T-032, T-033, T-035 | `HistoryStorePinTests.testPinMovesToPinnedGroup` (T-016 ✔), `HistoryStorePinTests.testUnpinReturnsToList` (T-016 ✔), `LocalShortcutMatcherTests.testOptionPTogglesPin` (T-029 ✔), `RowModelTests.testPinnedRowHasIndicatorAndKey` | In progress |
| F-27 | Pin placement | P1 | T-016, T-033, T-056 | `HistoryStorePinTests.testPinMovesToPinnedGroup` (T-016 ✔, store returns pins first = Top default), `HistoryStorePinTests.testPinsOrderedByPinOrder` (T-016 ✔), `PopupLayoutTests.testPinsTopThenSeparator`, `PopupLayoutTests.testPinsBottomAfterSeparator` | In progress |
| F-28 | Pin shortcut keys | P1 | T-029, T-057, T-058 | `LocalShortcutMatcherTests.testCommandKTriggersPinK` (T-029 ✔, matcher side), `PinKeyAssignerTests.testNeverAssignsAVWZ`, `LocalShortcutMatcherTests.testCommandPeriodTriggersPin` (T-029 ✔), `LocalShortcutMatcherTests.testNoneKeyNotTriggered` (T-029 ✔), `LocalShortcutMatcherTests.testPlainKGoesToQuery` (T-029 ✔) | In progress |
| F-29 | Pin rename / edit / reorder | P1 | T-058, T-060 | `PinsSettingsModelTests.testRenameShowsCustomTitleContentUnchanged`, `PreviewEditingTests.testEditPinContentPastesNewText`, `PinsSettingsModelTests.testReorderPersistsAfterReopen` | Planned |
| F-30 | Pins survive "Clear" | P0 | T-013, T-015, T-040 | `HistoryStoreDeleteTests.testClearUnpinnedKeepsPins` (T-015 ✔), `HistoryStoreRecordTests.testPinsNeverEvicted` (T-013 ✔), `ClearHistoryTests.testClearUnpinnedWithConfirmationKeepsPins` | In progress |
| F-31 | Preview panel | P1 | T-059 | `PreviewModelTests.testTextPreviewShowsAllLinesAndMetadata`, `PreviewModelTests.testImagePreviewShowsDimensionsAndBytes`, `PreviewModelTests.testAutoOpenAfterDelay`, `PreviewModelTests.testAutoOpenOffNeverOpens`, `PreviewModelTests.testControlSpaceToggles` | Planned |
| F-32 | Source-app tracking & icon | P1 | T-019, T-062 | `SourceAppTests.testFrontmostAppRecorded` (T-019 ✔), `SourceAppTests.testNSPasteboardSourceOverridesFrontmost` (T-019 ✔), `RowModelTests.testSourceNameIsSafari`, `RowModelTests.testAppIconShownOnlyWhenEnabled` | In progress |
| F-33 | Open Preferences | P0 | T-029, T-035, T-038 | `LocalShortcutMatcherTests.testCommandCommaOpensSettings` (T-029 ✔), `SettingsWindowControllerTests.testShowActivatesAndFocusesWindow`, `PopupCoordinatorTests.testCommandCommaOpensSettings` | In progress |
| F-34 | Close popup | P0 | T-029, T-030, T-032, T-038 | `LocalShortcutMatcherTests.testEscape` (T-029 ✔), `PopupPanelTests.testCloseDoesNotChangePasteboard`, `PopupCoordinatorTests.testEscapeClosesWithoutPasteboardChange`, `PopupViewModelTests.testFirstEscClearsQuerySecondCloses` | Planned |
| F-35 | History size limit | P0 | T-011, T-013, T-036 | `HistoryStoreRecordTests.testEvictsOldestWhenOverLimit` (T-013 ✔), `HistoryStoreRecordTests.testApplyRetentionLowersTo50` (T-013 ✔), `StorageSettingsModelTests.testLoweringSizeAppliesRetentionWithin1s`, `SettingsClampingTests.testHistorySizeClampsZeroToOne` (T-011 ✔), `SettingsClampingTests.testHistorySizeClampsTenThousandTo9999` (T-011 ✔) | In progress |
| F-36 | Sort order | P1 | T-013, T-051 | `HistoryStoreSortTests.testLastFirstAndCountOrders`, `HistoryStoreSortTests.testEvictionFollowsSortAfterChange`, `HistoryStoreRecordTests.testEvictionFollowsActiveSort` (T-013 ✔) | In progress |
| F-37 | De-duplication & copy count | P0 | T-013, T-020 | `HistoryStoreRecordTests.testDeduplicatesIdenticalText` (T-013 ✔), `HistoryStoreRecordTests.testMergeIncrementsCopyCountAndMovesToTop` (T-013 ✔), `HistoryStoreRecordTests.testMergeKeepsRicherRepresentationSet` (T-013 ✔, EC-12), `ClipBuilderTests.testSafariURLAndTextProduceOneHash` (T-020 ✔) | In progress |
| F-38 | Ignore by application | P0 | T-019, T-036 | `CaptureFilterTests.testIgnoredAppNotRecorded` (T-019 ✔), `CaptureFilterTests.testOtherAppStillRecorded` (T-019 ✔), `AppBundleResolverTests.testResolvesBundleIDFromHomeApplicationsApp`, `CaptureFilterTests.testOnlyListedAppsMode` (T-019 ✔) | In progress |
| F-39 | Ignore by pasteboard type | P0 | T-011, T-018, T-019, T-022, T-036 | `PrivacyMarkerTests.testConcealedTypeSkippedBeforeAnyDataRead` (T-018 ✔), `PrivacyOnDiskTests.testConcealedPayloadNeverWrittenToDisk` (T-022 ✔), `IgnoreSettingsModelTests.testBuiltInMarkersReadOnly`, `PrivacyMarkerTests.testMarkersNotRemovableFromRules` (T-018 ✔), `CaptureFilterTests.testIgnoredCustomTypeSkipped` (T-019 ✔), `SettingsStoreTests.testCaptureRulesAlwaysContainPrivacyMarkers` (T-011 ✔, F-39 AC2 rule) | In progress |
| F-40 | Ignore by regex | P1 | T-046 | `CaptureFilterTests.testRegexIgnoresMatchingText`, `CaptureFilterTests.testNonMatchingTextRecorded`, `CaptureFilterTests.testInvalidRegexIgnoredAtRuntime`, `IgnoreSettingsModelTests.testInvalidRegexFlagged` | Planned |
| F-41 | Pause recording / ignore next copy | P0 / P1 | T-019, T-034, T-036, T-047 | `StatusItemControllerTests.testOptionClickTogglesPauseAndDimsIcon`, `CaptureFilterTests.testPausedSkipsAll` (T-019 ✔, filter side), `ClipboardMonitorTests.testIgnoreNextSkipsExactlyOne`, `StatusItemControllerTests.testOptionShiftClickIgnoresNext` | In progress |
| F-42 | Forget cleared secrets | P0 | T-023 | `ForgetClearedSecretTests.testClearedPasteboardRemovesLastRecordedItemWithin1s` (T-023 ✔), `ForgetClearedSecretTests.testForgottenItemIsScrubbed` (T-023 ✔), `ForgetClearedSecretTests.testClearAfterAnotherCopyDoesNotRemoveOlderItem` (T-023 ✔), `ForgetClearedSecretTests.testOwnClearDoesNotForget` (T-023 ✔) | Done |
| F-43 | Clear history | P0 | T-015, T-029, T-036, T-040 | `ClearHistoryTests.testClearUnpinnedWithConfirmationKeepsPins`, `ClearHistoryTests.testClearAllRemovesPins`, `ClearHistoryTests.testNoDialogWhenConfirmOff`, `ClearHistoryTests.testPopupClosesAfterClear`, `LocalShortcutMatcherTests.testClearChords` (T-029 ✔), `HistoryStoreDeleteTests.testClearUnpinnedKeepsPins` (T-015 ✔, store side), `HistoryStoreDeleteTests.testClearAllRemovesEverything` (T-015 ✔, store side) | In progress |
| F-44 | Clear on quit | P1 | T-063 | `LifecycleCoordinatorTests.testClearOnQuitKeepsPins`, `LifecycleCoordinatorTests.testClearOnQuitOffKeepsAll` | Planned |
| F-45 | Clear system clipboard on clear | P1 | T-063 | `ClearHistoryTests.testClearsSystemPasteboardWhenEnabled` | Planned |
| F-46 | Show/hide menu bar icon | P1 | T-064 | `StatusItemControllerTests.testHideRemovesStatusItemHotkeyStillWorks`, `AppDelegateTests.testReopenOpensSettings` | Planned |
| F-47 | Menu bar icon style | P1 | T-064 | `StatusItemControllerTests.testStyleChangeAppliesWithoutRelaunch`, `MenuBarIconStyleTests.testAllStylesAreTemplateImages` | Planned |
| F-48 | Recent copy in menu bar | P1 | T-065 | `RecentCopyTitleTests.testTruncatesTo20WithEllipsis` | Planned |
| F-49 | Popup size | P1 | T-066 | `PopupSizeTests.testResizedFrameRestored`, `PopupSizeTests.testMinimumHeightThreeRows` | Planned |
| F-50 | Visible item count / truncation | P1 | T-066 | `RowModelTests.testLongLineTruncatesWithEllipsis`, `RowModelTests.testMultilineShowsFirstLineOnly`, `PopupSizeTests.testMaxVisibleRowsFive`, `PopupSizeTests.testMaxVisibleRowsZeroUsesSavedSize` | Planned |
| F-51 | Image row height | P1 | T-067 | `RowModelTests.testImageRowHeightCapped`, `RowModelTests.testImageHeightChangeUpdatesLive` | Planned |
| F-52 | Show special whitespace symbols | P1 | T-067 | `SpecialSymbolsTests.testTabAndEdgeSpacesVisible`, `SpecialSymbolsTests.testToggleAppliesToExistingItems` | Planned |
| F-53 | Header / footer visibility | P1 | T-068 | `PopupLayoutTests.testFooterHiddenShortcutsStillWork`, `PopupLayoutTests.testHeaderHiddenSearchFieldStillFocused` | Planned |
| F-54 | Launch at login | P0 | T-037 | `LoginItemControllerTests.testToggleRegistersAndUnregisters`, `LoginItemControllerTests.testDefaultOffNeverAutoRegisters`, Manual: log out and in (AC1) | Planned |
| F-55 | Automatic updates (Sparkle) | P1 | T-072, T-088 | `UpdateSettingsModelTests.testAutoCheckToggleBindsToUpdater`, `UpdateSettingsModelTests.testCheckNowCallsUpdater`, `SparkleConfigTests.testAutoCheckOffMeansNoScheduledCheck`, `AppcastSignatureTests.testSignatureVerifiesWithPublicKey` | Planned |
| F-56 | Localization | P1 | T-083 | `LocalizationCatalogTests.testGermanCatalogCoversSettings`, `LocalizationCatalogTests.testMissingTranslationFallsBackToEnglish`, `PseudoLocalizationUITests.testGermanSettingsLabels` | Planned |
| F-57 | VoiceOver accessibility | P1 | T-082 | `AccessibilityLabelTests.testRowLabelIncludesTitleTypeAndPinned`, `AccessibilityLabelTests.testSearchFieldLabelled`, Manual: VoiceOver script | Planned |
| F-58 | Create item from search text | P1 | T-069 | `PopupViewModelTests.testReturnWithNoResultsCreatesItem`, `PopupViewModelTests.testCreatedItemIsCopiedToPasteboard` | Planned |
| F-59 | Notifications | P1 | T-070 | `NotificationServiceTests.testNotifiesOnCopyWhenEnabled`, `NotificationServiceTests.testNoNotificationWhenOff` | Planned |
| F-60 | Shortcuts.app actions | P1 | T-071 | `IntentsServiceTests.testGetItemAtPosition2ReturnsB`, `IntentsServiceTests.testClearKeepsPins`, `IntentsServiceTests.testGetSelectedWhenOpenAndClosed`, `IntentsServiceTests.testDeleteAtPosition2RemovesFromDisk` | Planned |
| F-61 | Universal Clipboard control | P1 | T-047 | `CaptureFilterTests.testRemoteClipboardIgnoredWhenToggleOn`, `IgnoreSettingsModelTests.testRemoteToggleAddsAndRemovesType`, Manual: iPhone copy | Planned |
| F-62 | JSON export / import | P2 | T-097 | `ExportImportTests.testExportsTwelveRecordsWithFields`, `ExportImportTests.testImportRestoresOrderAndPins`, `ExportImportTests.testMalformedFileChangesNothing` | Planned |
| F-63 | Per-item expiry | P2 | T-091, T-094 | `ExpirySweepTests.testUnpinnedOlderThan7DaysRemovedOnSweep`, `ExpirySweepTests.testPerItemTTLRemovedAfter61Minutes`, `ExpirySweepTests.testExpiredItemScrubbed` | Planned |
| F-64 | Favorites / snippets group | P2 | T-091, T-096 | `SnippetsTests.testAddSnippetShowsInSection`, `SnippetsTests.testSnippetSurvivesClearAll`, `SnippetsViewTests.testCommandZeroShowsOnlySnippets` | Planned |
| F-65 | Secure deletion | P2 (mechanism in M1) | T-012, T-015, T-092 | `DatabaseSetupTests.testSecureDeleteIsOnForEveryConnection` (T-012 ✔), `SecureDeletionTests.testDeletedStringNotFoundInAnyFile` (T-015 ✔), `SecureDeletionTests.testEvictedStringNotFoundInAnyFile` (T-015 ✔), `SecureDeletionTests.testClearedStringNotFoundInAnyFile` (T-015 ✔), `SecureDeletionTests.testWALTruncatedAfterDelete` (T-015 ✔), `SecureDeletionTests.testDeletedBlobBytesNotFound` (T-015 ✔), `SecureDeletionEndToEndTests.testZZSecretGoneAfterDeleteAndQuit` | In progress |
| F-66 | Maximum item size | P2 | T-093 | `MaxItemSizeTests.testSixtyMBTextSkippedWithNotice`, `MaxItemSizeTests.testNoticeShownOncePerCopy`, `PopupOpenPerformanceTests.testPopupUnder100msAfterOversizeCopy` | Planned |
| F-67 | Protected (non-evictable) items | P2 | T-091, T-095 | `HistoryStoreProtectTests.testProtectedSurvivesEviction`, `HistoryStoreProtectTests.testClearKeepsProtected`, `HistoryStoreProtectTests.testClearAllRemovesProtected` | Planned |
| F-68 | Save image to file | P2 | T-100 | `SaveImageTests.testCommandSWritesPNGWithIdenticalDimensions` | Planned |

**Check:** 68 of 68 F-IDs are present, and each has at least one T-ID.

## 2. Non-functional requirements (NFR-01 … NFR-19)

| NFR-ID | Category | Requirement (short) | T-IDs | Test names (planned) | Status |
|---|---|---|---|---|---|
| NFR-01 | Performance | Popup <100 ms @1,000 items | T-033, T-073, **T-074** | `PopupOpenPerformanceTests.testPopupOpensUnder100msMedianWith1000Items` | Planned |
| NFR-02 | Performance | Search <50 ms p95 per keystroke | T-024, T-073, **T-075** | `SearchPerformanceTests.testExactP95Under50ms`, `SearchPerformanceTests.testFuzzyP95Under50ms`, `SearchPerformanceTests.testRegexP95Under50ms`, `SearchPerformanceTests.testMixedP95Under50ms` | Planned |
| NFR-03 | Performance | Idle CPU <1% | T-021, **T-076** | `IdleCPUTests.testIdleCPUBelowOnePercent`, `ClipboardMonitorTests.testNoReadWhenChangeCountUnchanged` (T-021 ✔, design) | In progress |
| NFR-04 | Performance | RSS <80 MB @1,000 text items | T-073, **T-077** | `MemoryFootprintTests.testRSSUnder80MBWith1000TextItems`, `MemoryFootprintTests.testLargeImageFootprintReturnsAfterClose` | Planned |
| NFR-05 | Performance | Off-main polling and reads, no hangs >250 ms | T-017, T-021, **T-078** | `ClipboardMonitorTests.testPollingNeverRunsOnMainThread` (T-021 ✔), `MainThreadResponsivenessTests.testHundredRapidCopiesNoHangOver250ms` | In progress |
| NFR-06 | Performance | 10 MB copy without hang; index ≤100,000 chars | T-016, T-020, T-024, **T-078** | `LargeCopyTests.test10MBTextRecordedWithoutHang`, `LargeCopyTests.testSearchIndexUsesFirst100kOf10MB`, `SearchIndexTests.testIndexesFirst100kCharacters` (T-024 ✔), `ClipBuilderTests.testSearchTextCappedAt100kChars` (T-020 ✔), `HistoryStorePinTests.testSearchDocumentsCapTextAt100k` (T-016 ✔) | In progress |
| NFR-07 | Performance | Long fuzzy query never crashes; fallback to exact | T-048, **T-079** | `FuzzyRobustnessTests.test1000CharQueryFuzzyNoCrash`, `FuzzyRobustnessTests.test1000CharQueryMixedNoCrash`, `FuzzyRobustnessTests.testRandomizedQueriesNeverCrash`, `FuzzySearchEngineTests.testQueryOver64FallsBackToExact` | Planned |
| NFR-08 | Privacy | No network except Sparkle; no telemetry | **T-042**, T-072 | `NetworkPolicyTests.testNoNetworkAPIsOutsideUpdates`, `DependencyAuditTests.testResolvedPackagesAreAllowlisted`, `SparkleConfigTests.testSystemProfilingDisabled`, `SparkleConfigTests.testAutoCheckOffMeansNoScheduledCheck`, Manual: `nettop` 24 h | Planned |
| NFR-09 | Privacy | Data only in Application Support/clipAny and the preferences domain | T-009, T-012, **T-043** | `AppPathsTests.testProductionPathIsApplicationSupportClipAny` (T-009 ✔), `AppPathsTests.testCreatesDirectoryWith0700` (T-009 ✔), `AppPathsTests.testDataDirOverrideIgnoredInRelease` (T-009 ✔), `DataLocationTests.testAllFilesWrittenUnderDataDirectory`, `DataLocationTests.testTestsNeverUseProductionPaths`, Manual: `fs_usage` | In progress |
| NFR-10 | Privacy | Erase all data | T-011, **T-041** | `EraseAllDataTests.testDeletesDataDirectoryAndPreferences`, `EraseAllDataTests.testStopsMonitorAndClosesStoreBeforeDeleting`, `SettingsStoreTests.testResetToDefaults` (T-011 ✔) | In progress |
| NFR-11 | Privacy | Concealed / transient / auto-generated never on disk | **T-018**, **T-022** | `PrivacyMarkerTests.testConcealedTypeSkippedBeforeAnyDataRead` (T-018 ✔, `dataReadCount == 0`), `PrivacyMarkerTests.testTransientTypeSkipped` (T-018 ✔), `PrivacyMarkerTests.testAutoGeneratedTypeSkipped` (T-018 ✔), `PrivacyOnDiskTests.testConcealedPayloadNeverWrittenToDisk` (T-022 ✔), `PrivacyOnDiskTests.testTransientPayloadNeverWrittenToDisk` (T-022 ✔), `PrivacyOnDiskTests.testAutoGeneratedPayloadNeverWrittenToDisk` (T-022 ✔) | Done |
| NFR-12 | Security | Hardened Runtime; Accessibility prompt only on 2 user actions | T-025, **T-039**, T-085, T-098 | `AccessibilityPermissionTests.testIsTrustedNeverPrompts` (T-025 ✔), `AccessibilityPrompterTests.testPromptPassesPromptOptionTrue` (T-025 ✔), `AccessibilityPromptPolicyTests.testFreshInstallLaunchCopySelectDeleteNeverPrompts`, `AccessibilityPromptPolicyTests.testGrantAccessClickPromptsExactlyOnce`, `AccessibilityPromptPolicyTests.testEnablingAutoPasteUntrustedShowsExplanationAndPrompts`, `EntitlementsTests.testEntitlementsFileIsEmpty`, `scripts/verify-signature.sh` | In progress |
| NFR-13 | Security | 0600/0700; deleted content scrubbed | T-012, T-015, **T-043**, T-092 | `FilePermissionTests.testDatabaseFilesAre0600AndDirectory0700` (T-012 ✔), `FilePermissionTests.testPermissionsReassertedAtOpen` (T-012 ✔, store level), `FilePermissionTests.testPermissionsReassertedAtLaunch`, `SecureDeletionTests.testDeletedStringNotFoundInAnyFile` (T-015 ✔), `SecureDeletionEndToEndTests.testZZSecretGoneAfterClearAllAndQuit` | In progress |
| NFR-14 | Accessibility | VoiceOver labels, keyboard-only, Reduce Motion, Increase Contrast | **T-082** | `AccessibilityAuditUITests.testPopupPassesAudit`, `AccessibilityAuditUITests.testSettingsPassesAudit`, `KeyboardOnlyUITests.testFullFlowWithoutMouse`, `ReduceMotionTests.testPreviewAnimationDisabled`, `IncreaseContrastTests.testHighlightUsesHighContrastColours` | Planned |
| NFR-15 | Localization | String Catalogs, no hard-coded strings | **T-083** | `LocalizationCatalogTests.testNoStaleOrMissingEntries`, `PseudoLocalizationUITests.testNoUnlocalizedTextInSettings` | Planned |
| NFR-16 | Compatibility | macOS 14+, arm64 | T-003, T-007, T-086, **T-090** | `BuildSettingsTests.testDeploymentTargetIs14AndArm64Only` (T-003 ✔), `BuildSettingsTests.testRunningOnMacOS14OrLater`, CI `lipo -archs` step; CI workflow on `macos-14` (T-007, actionlint + `make ci` locally) | In progress |
| NFR-17 | Distribution | Developer ID, notarized, stapled; Sparkle EdDSA over HTTPS | **T-085**, **T-086**, **T-087**, **T-088**, **T-089** | `scripts/verify-signature.sh`, `scripts/notarize.sh` (`spctl`, `stapler validate`), `AppcastSignatureTests.testSignatureVerifiesWithPublicKey`, `AppcastSignatureTests.testAppcastEnclosureIsHTTPS` | Planned |
| NFR-18 | Reliability | No history loss; transactional writes | T-012, T-013, **T-081** | `HistoryStoreRecordTests.testRecordIsAtomicOnInjectedFailure` (T-013 ✔), `ReliabilityTests.testKill9DuringRapidCopiesLeavesIntactDatabase`, `WakeReloadTests.testWakeReloadsAndCountUnchanged` | In progress |
| NFR-19 | Reliability | Status item <1 s, first popup <300 ms @9,999 items | T-038, T-073, **T-080** | `StartupPerformanceTests.testStatusItemUnder1sWith9999Items`, `StartupPerformanceTests.testFirstPopupUnder300ms`, `AppEnvironmentTests.testStatusItemCreatedBeforeStoreOpens` | Planned |

**Check:** 19 of 19 NFR-IDs are present, and each has at least one T-ID. **Bold** marks the dedicated task for that NFR. Every performance budget (NFR-01 to NFR-07, NFR-19) has its own performance-test task: T-074 to T-080.

## 3. Edge cases (EC-01 … EC-32), for information

| EC | T-IDs | EC | T-IDs |
|---|---|---|---|
| EC-01 | T-014, T-059, T-078, T-093 | EC-17 | T-019 |
| EC-02 | T-014, T-077 | EC-18 | T-010, T-020 |
| EC-03 | T-014, T-084 | EC-19 | T-048, T-079 |
| EC-04 | T-010, T-042, T-059 | EC-20 | T-047 |
| EC-05 | T-018, T-022 | EC-21 | T-029, T-053 |
| EC-06 | T-018, T-022 | EC-22 | T-026 |
| EC-07 | T-018, T-022 | EC-23 | T-029 |
| EC-08 | T-023 | EC-24 | T-015, T-092 |
| EC-09 | T-046, T-047 (mitigations: regex ignore, ignore-next). The limitation is documented in the Ignore tab help text | EC-25 | T-013, T-017, T-021 |
| EC-10 | T-036 (built-in and default types shown transparently) | EC-26 | T-028 |
| EC-11 | T-013 | EC-27 | T-030 |
| EC-12 | T-013, T-020 | EC-28 | T-013 |
| EC-13 | T-021, T-081 | EC-29 | T-039 |
| EC-14 | T-031, T-055 | EC-30 | T-032, T-084 |
| EC-15 | T-030, T-031, T-055 | EC-31 | No task. The v1 default is "not excluded from capture", per requirements. The opt-in setting is deferred past v1. |
| EC-16 | T-028, T-030 | EC-32 | T-017 |

## 4. Task → requirement map (no orphan tasks)

| T-ID | Milestone | Covers |
|---|---|---|
| T-001 | M0 | INFRA (repository skeleton) |
| T-002 | M0 | INFRA (SwiftPM package) |
| T-003 | M0 | INFRA, NFR-16 |
| T-004 | M0 | INFRA, F-01 |
| T-005 | M0 | INFRA (lint guards for NFR-08, NFR-12, NFR-15) |
| T-006 | M0 | INFRA (tool bootstrap) |
| T-007 | M0 | INFRA, NFR-16 |
| T-008 | M0 | INFRA (coverage) |
| T-009 | M1 | INFRA, NFR-09 |
| T-010 | M1 | INFRA, F-03, EC-04, EC-18 |
| T-011 | M1 | F-35, F-01, F-39, NFR-10 |
| T-012 | M1 | NFR-13, NFR-09, NFR-18, F-65 |
| T-013 | M1 | F-37, F-35, F-30, F-36, NFR-18 |
| T-014 | M1 | F-03, F-04, F-05, NFR-09 |
| T-015 | M1 | F-25, F-30, F-43, F-65, NFR-13 |
| T-016 | M1 | F-26, F-27, F-14, NFR-06 |
| T-017 | M1 | F-01, F-23, NFR-05 |
| T-018 | M1 | NFR-11, F-39 |
| T-019 | M1 | F-38, F-39, F-02, F-41, F-32 |
| T-020 | M1 | F-02, F-03, F-04, F-05, F-06, F-37, NFR-06 |
| T-021 | M1 | F-01, NFR-05, NFR-03 |
| T-022 | M1 | NFR-11, F-39 |
| T-023 | M1 | F-42 |
| T-024 | M1 | F-14, F-15, NFR-06, NFR-02 |
| T-025 | M1 | NFR-12 |
| T-026 | M1 | F-21, F-22, F-23, F-03, F-05 |
| T-027 | M1 | F-08, F-10 |
| T-028 | M1 | F-08 |
| T-029 | M1 | F-19, F-20, F-23, F-24, F-25, F-26, F-33, F-34, F-43 |
| T-030 | M1 | F-34 |
| T-031 | M1 | F-11, F-12, F-13 |
| T-032 | M1 | F-14, F-19, F-20, F-21, F-25, F-26, F-34 |
| T-033 | M1 | F-14, F-19, F-20, F-26, F-27, F-04, NFR-01 |
| T-034 | M1 | F-13, F-41, F-01 |
| T-035 | M1 | F-08, F-23, F-24, F-25, F-26, F-33 |
| T-036 | M1 | F-35, F-38, F-39, F-41, F-43, F-01 |
| T-037 | M1 | F-54 |
| T-038 | M1 | F-01, F-08, F-11, F-13, F-21, F-22, F-24, F-33, F-34, NFR-19 |
| T-039 | M1 | NFR-12, F-22, F-24 |
| T-040 | M1 | F-43, F-30 |
| T-041 | M1 | NFR-10 |
| T-042 | M1 | NFR-08 |
| T-043 | M1 | NFR-09, NFR-13 |
| T-044 | M1 | INFRA (coverage gate, migration fixture) |
| T-045 | M2 | F-07 |
| T-046 | M2 | F-40 |
| T-047 | M2 | F-41, F-61 |
| T-048 | M2 | F-15, NFR-07 |
| T-049 | M2 | F-15 |
| T-050 | M2 | F-15 |
| T-051 | M2 | F-36 |
| T-052 | M2 | F-16 |
| T-053 | M2 | F-17 |
| T-054 | M2 | F-09, F-08 |
| T-055 | M2 | F-12, F-11 |
| T-056 | M2 | F-27 |
| T-057 | M2 | F-28 |
| T-058 | M2 | F-29, F-28 |
| T-059 | M2 | F-31 |
| T-060 | M2 | F-29 |
| T-061 | M2 | F-18 |
| T-062 | M2 | F-32 |
| T-063 | M2 | F-44, F-45 |
| T-064 | M2 | F-46, F-47 |
| T-065 | M2 | F-48 |
| T-066 | M2 | F-49, F-50 |
| T-067 | M2 | F-51, F-52, F-06 |
| T-068 | M2 | F-53 |
| T-069 | M2 | F-58 |
| T-070 | M2 | F-59 |
| T-071 | M2 | F-60 |
| T-072 | M2 | F-55, NFR-08 |
| T-073 | M3 | NFR-01, NFR-02, NFR-04, NFR-19 |
| T-074 | M3 | NFR-01, F-08 |
| T-075 | M3 | NFR-02 |
| T-076 | M3 | NFR-03 |
| T-077 | M3 | NFR-04 |
| T-078 | M3 | NFR-05, NFR-06 |
| T-079 | M3 | NFR-07 |
| T-080 | M3 | NFR-19 |
| T-081 | M3 | NFR-18 |
| T-082 | M3 | F-57, NFR-14 |
| T-083 | M3 | F-56, NFR-15 |
| T-084 | M3 | F-05 (EC-03, EC-30) |
| T-085 | M4 | NFR-12, NFR-17 |
| T-086 | M4 | NFR-17, NFR-16 |
| T-087 | M4 | NFR-17 |
| T-088 | M4 | NFR-17, F-55 |
| T-089 | M4 | NFR-17 |
| T-090 | M4 | NFR-16 |
| T-091 | M5 | INFRA, F-63, F-64, F-67 |
| T-092 | M5 | F-65, NFR-13 |
| T-093 | M5 | F-66 |
| T-094 | M5 | F-63 |
| T-095 | M5 | F-67 |
| T-096 | M5 | F-64 |
| T-097 | M5 | F-62 |
| T-098 | M5 | F-10, F-22, NFR-12 |
| T-099 | M5 | F-06 |
| T-100 | M5 | F-68 |

**Check:** 100 of 100 T-IDs map to at least one F-ID, NFR-ID or INFRA. No orphan tasks.

### 4.1 INFRA tasks: checks and tests (real names, filled in by the executor)

| T-ID | Checks / tests | Status |
|---|---|---|
| T-001 | `scripts/check-skeleton.sh` (lists the 11 required directories of architecture §2.1, exits non-zero if one is missing); `.gitignore` covers `*.xcodeproj/`, `.build/`, `.swiftpm/`, `DerivedData/`, `.tools/`, `*.xcresult`, `/coverage*` | Done |
| T-002 | `ClipSharedSmokeTests.testModuleLoads`, `ClipSharedSmokeTests.testTestSupportModuleLoads`, `ClipSettingsSmokeTests.testModuleLoads`, `ClipSettingsUISmokeTests.testModuleLoads`, `ClipHistorySmokeTests.testModuleLoads`, `ClipMonitorSmokeTests.testModuleLoads`, `ClipSearchSmokeTests.testModuleLoads`, `ClipPermissionsSmokeTests.testModuleLoads`, `ClipPasterSmokeTests.testModuleLoads`, `ClipHotkeysSmokeTests.testModuleLoads`, `ClipPopupUISmokeTests.testModuleLoads`, `ClipMenuBarSmokeTests.testModuleLoads`, `ClipUpdatesSmokeTests.testModuleLoads`, `PerfKitSmokeTests.testHarnessRuns` (XCTest); `Package.resolved` pins GRDB 7.12.0, KeyboardShortcuts 2.4.0, Sparkle 2.10.1. Xcode 16.x run deferred to the first CI run (T-089) | Done (host toolchain) |
| T-003 | `BuildSettingsTests.testDeploymentTargetIs14AndArm64Only`, `BuildSettingsTests.testBundleIdentifierComesFromAppBundleID` (app-hosted, Swift Testing); `AppPerfHarnessTests.testMeasureHarnessRunsInsideTheApp` (Performance plan smoke test); `xcodebuild -list` shows `clipAny` and `clipAny-Perf` | Done |
| T-004 | `AppLaunchTests.testActivationPolicyIsAccessory`, `AppLaunchTests.testDelegateCreatesStatusItemWithTemplateImageAndQuitItem`, `InfoPlistTests.testLSUIElementIsTrue` (app-hosted); `LaunchUITests.testAppLaunchesWithoutDockIconAndOneStatusItem`, `LaunchUITests.testQuitMenuItemTerminatesTheApp` (XCUITest, Unit plan; status-item parts skipped on macOS 26+ hosts where MenuBarAgent hosts status items, run on macOS 14 CI, T-089) | Done (UI status-item checks pending CI) |
| T-005 | `scripts/test-lint-rules.sh`: custom rules `no_print`, `no_global_key_monitor`, `ax_prompt_single_site`, `no_network_outside_updates`, `no_html_attributed_string`, `no_userdefaults_standard`, `todo_without_task_id` each fire once on their fixture; the allowed sites (`ClipPermissions/AccessibilityPrompter.swift`, `Sources/ClipUpdates/`, `Sources/ClipSettings/`, `App/`) stay silent; `scripts/lint.sh` clean | Done |
| T-006 | `scripts/bootstrap.sh` (downloads XcodeGen 2.46.0, SwiftLint 0.65.1, SwiftFormat 0.64.6, actionlint 1.7.12; SHA-256 verified), `scripts/bootstrap.sh --verify-only` / `--self-test` (tampered checksum → non-zero), `scripts/select-xcode.sh --self-test` (cases a–d plus CLT, newest Xcode_16*, local Xcode 16); clean-clone `make bootstrap generate lint build test` exit 0 | Done |
| T-007 | `.tools/bin/actionlint .github/workflows/ci.yml` (exit 0), `scripts/ci-local.sh --check-parity`, `scripts/ci-local.sh --self-test` (seeded `print("x")` fails at `lint`; swapped workflow fails parity), `scripts/check-module-deps.sh --self-test` (`ClipPopupUI → ClipHistory` rejected), `CLIPANY_ALLOW_ANY_XCODE=1 make ci` (9/9 steps). Green first push on `macos-14`: manual item in T-089 | Done (remote CI run pending, T-089) |
| T-008 | `scripts/coverage-gate.sh --self-test` (79% fixture fails with `COVERAGE_ENFORCE=1`, passes report-only, 80% passes, lcov aggregated per target); `coverage` step writes `coverage.lcov` + `coverage-summary.txt` (report-only in M0); CI upload of both: pending a GitHub run (T-089) | Done (CI upload pending, T-089) |
| T-009 | `AppConfigTests.testFallbackValues`, `AppConfigTests.testInfoDictionaryValuesWin`, `AppConfigTests.testMissingOrEmptyInfoValuesFallBack`, `AppConfigTests.testFromBundleWithoutInfoPlistFallsBack`, `AppConfigTests.testCurrentIsNeverEmpty`, `AppConfigConsistencyTests.testFallbackMatchesProjectYML`, `AppConfigConsistencyTests.testFallbackIsTheOnlySwiftLiteral` (the DoD grep check), `AppPathsTests.testProductionPathIsApplicationSupportClipAny`, `AppPathsTests.testProductNameDrivesDirectoryName`, `AppPathsTests.testCreatesDirectoryWith0700`, `AppPathsTests.testDataDirOverrideIgnoredInRelease`, `AppPathsTests.testEmptyOverrideIsIgnored`, `LogTests.testSubsystemIsBundleIdentifier`, `LogTests.testCategoriesMatchArchitecture`, `ManualClockTests.testSleepResumesOnAdvance`, `ManualClockTests.testPastDeadlineReturnsImmediately`, `ManualClockTests.testSleepersWakeInDeadlineOrder`, `ManualClockTests.testCancellationThrows`, `ManualClockTests.testCancelledBeforeSleepingThrows` (all in `ClipSharedTests`) | Done |
| T-010 | `PinKeyTests.testDisallowsAVWZAndDigits`, `PinKeyTests.testAllowsDocumentedSymbols`, `PinKeyTests.testAllowedSetIsLettersBToYMinusVWThenSymbols`, `PinKeyTests.testLowercaseLettersNormaliseToUppercase`, `PinKeyTests.testCodableRoundTripAndRejectsInvalid`, `ClipContentTests.testPlainTextDerivedFromRTF` (F-03), `ClipContentTests.testPlainTextRepresentationWins`, `ClipContentTests.testPlainTextFromHTMLWithoutNetwork` (EC-04), `ClipContentTests.testHTMLEntitiesAndUnknownEntitiesKept`, `ClipContentTests.testNoTextualRepresentationIsNil`, `ClipContentTests.testFileURLsParsedInOrder`, `TitleSanitizerTests.testFirstLineOnly`, `TitleSanitizerTests.testHundredObjectReplacementCharactersStripped` (EC-18), `TitleSanitizerTests.testSkipsBlankLeadingLines`, `TitleSanitizerTests.testKeepsLeadingAndTrailingSpacesAndTabs`, `TitleSanitizerTests.testCappedAt1000Characters`, `HexColorTests.testParsesHashRRGGBB`, `HexColorTests.testParsesHashRRGGBBAA`, `HexColorTests.testRejectsOtherForms`, `ContentHashTests.testTextHashIsNFCNormalisedAndNotTrimmed`, `ContentHashTests.testKindPrefixesSeparateEqualCanonicalForms`, `ContentHashTests.testNewClipByteSizeDefaultsToRepresentationBytes` (all in `ClipSharedTests`); strict concurrency, no `@unchecked Sendable` | Done |
| T-011 | `SettingsDefaultsTests.testEveryKeyHasDocumentedDefault` (every §5 row: 43 `SettingsKey`s with their §5 defaults, plus the 13 rows owned elsewhere listed), `SettingsDefaultsTests.testKeysAreUnique`, `SettingsClampingTests.testHistorySizeClampsZeroToOne`, `SettingsClampingTests.testHistorySizeClampsTenThousandTo9999`, `SettingsClampingTests.testCheckIntervalClampedTo100Through2000`, `SettingsClampingTests.testAllRangedSettingsClamp`, `SettingsClampingTests.testOutOfRangeStoredValuesClampOnRead`, `SettingsStoreTests.testCaptureRulesAlwaysContainPrivacyMarkers`, `SettingsStoreTests.testCaptureRulesReflectSettings`, `SettingsStoreTests.testCaptureRulesStreamEmitsOnChange`, `SettingsStoreTests.testResetToDefaults`, `SettingsStoreTests.testValuesPersistAcrossInstances`, `SettingsStoreTests.testObservationFiresOnChangeAndReset`, `SettingsStoreTests.testScreenChoiceStorageRoundTrip` (all in `ClipSettingsTests`) | Done |
| T-012 | `DatabaseSetupTests.testSecureDeleteIsOnForEveryConnection` (writer, several concurrent pool readers, in-memory queue), `DatabaseSetupTests.testForeignKeysOn`, `DatabaseSetupTests.testJournalModeIsWAL`, `DatabaseSetupTests.testMigratorAppliesV1Schema`, `DatabaseSetupTests.testRefusesFutureMigration`, `DatabaseSetupTests.testReopensExistingDatabase`, `DatabaseSetupTests.testDataDirectoryExcludedFromBackup`, `FilePermissionTests.testDatabaseFilesAre0600AndDirectory0700`, `FilePermissionTests.testPermissionsReassertedAtOpen` (all in `ClipHistoryTests`) | Done |
| T-013 | `HistoryStoreRecordTests.testInsertsNewText`, `HistoryStoreRecordTests.testDeduplicatesIdenticalText`, `HistoryStoreRecordTests.testMergeIncrementsCopyCountAndMovesToTop` (F-37 AC1), `HistoryStoreRecordTests.testMergeKeepsRicherRepresentationSet` (EC-12), `HistoryStoreRecordTests.testEvictsOldestWhenOverLimit` (F-35 AC1), `HistoryStoreRecordTests.testPinsNeverEvicted` (F-30 AC2), `HistoryStoreRecordTests.testSizeOneWithFivePinsTwentyCopiesNoCrash` (EC-28), `HistoryStoreRecordTests.testEvictionFollowsActiveSort` (F-36 AC2), `HistoryStoreRecordTests.testNewItemNeverEvicted` (I-03), `HistoryStoreRecordTests.testApplyRetentionLowersTo50` (F-35 AC2, store side), `HistoryStoreRecordTests.testRecordIsAtomicOnInjectedFailure` (NFR-18), `HistoryStoreRecordTests.testTouchUpdatesLastCopiedOnly` (EC-25, I-02), `HistoryStoreRecordTests.testSetOCRTextAndForget` (all in `ClipHistoryTests`) | Done |
| T-014 | `BlobStoreTests.testWritesFile0600`, `BlobStoreTests.testScrubZeroFillsThenUnlinks` (zero-fill observed after fsync, before truncate/unlink), `BlobStoreTests.testSweepOrphansRemovesUnreferencedAndTmp`, `HistoryStoreContentTests.testLargeRepresentationStoredAsBlob` (F-04, thumbnail + pixel size inline), `HistoryStoreContentTests.testSmallRepresentationInline`, `HistoryStoreContentTests.testContentLoadsLazilyNotInSummaries` (F-03 lazy; SQL trace), `HistoryStoreContentTests.testFailedTransactionScrubsWrittenBlob`, `HistoryStoreContentTests.testMergeWithoutReplacementScrubsUnusedBlob`, `HistoryStoreContentTests.testMultiFileRepresentationsKeepItemIndex` (F-05, EC-03), `HistoryStoreContentTests.testOpenSweepsOrphanBlobs` (all in `ClipHistoryTests`) | Done |
| T-015 | `HistoryStoreDeleteTests.testDeleteRemovesItemAndRepresentations` (F-25 AC1 disk), `HistoryStoreDeleteTests.testClearUnpinnedKeepsPins` (F-43 AC1, F-30 AC1), `HistoryStoreDeleteTests.testClearAllRemovesEverything` (F-43 AC2), `SecureDeletionTests.testDeletedStringNotFoundInAnyFile`, `SecureDeletionTests.testEvictedStringNotFoundInAnyFile`, `SecureDeletionTests.testClearedStringNotFoundInAnyFile` (F-65 AC1 for delete, evict, clear: grep over every file after `close()`), `SecureDeletionTests.testWALTruncatedAfterDelete` (1 s debounce on `ManualClock`, restarted by a second delete), `SecureDeletionTests.testDeletedBlobBytesNotFound`, `SecureDeletionTests.testCloseCheckpointsImmediately` (all in `ClipHistoryTests`) | Done |
| T-016 | `HistoryStoreObservationTests.testSummaryChangesEmitsOnRecord` (record, merge, pin, delete), `HistoryStoreObservationTests.testSummaryChangesOnDiskAcrossConnections`, `HistoryStoreObservationTests.testSummariesExcludeBlobColumns` (SQL trace, one-shot and observed), `HistoryStoreObservationTests.testSummaryAtPositionIsUnpinnedFirst` (I-13 store side), `HistoryStoreObservationTests.testDatabaseSizeBytes`, `HistoryStorePinTests.testPinMovesToPinnedGroup` (F-26 AC1, F-27 Top default), `HistoryStorePinTests.testUnpinReturnsToList` (F-26 AC2), `HistoryStorePinTests.testPinsOrderedByPinOrder` (incl. `movePin`), `HistoryStorePinTests.testSearchDocumentsCapTextAt100k` (NFR-06), `HistoryStorePinTests.testSetPinKeyMovesKeyAndCustomTitle`, `HistoryStorePinTests.testReplaceTextAndInsertManualText` (store side of T-058/T-060/T-069; those tasks still own their UI tests) (all in `ClipHistoryTests`) | Done |
| T-017 | `PasteboardServiceTests.testSnapshotReadsAllTypesOfAllItems` (dynamic and promised types listed but not read), `PasteboardServiceTests.testRetriesOnceWhenChangeCountMovesMidRead` (EC-32), `PasteboardServiceTests.testGivesUpAfterTwoUnstableReads` (EC-32), `PasteboardServiceTests.testWriteRecordsSelfChangeCount` (EC-25, ring of 8), `PasteboardServiceTests.testPlainTextWriteKeepsFileURLs` (F-23 AC2 service side), `PasteboardServiceTests.testClearContents`, `PasteboardServiceTests.testSnapshotStopsWhenLargerThanLimit`, `PasteboardServiceTests.testChangeCountReadsNoContent`, `SystemPasteboardTests.testRoundTripOnPrivatePasteboard` (unique `NSPasteboard(name:)`, through the actor), `SystemPasteboardTests.testAdapterReadsItemsAndIgnoresOutOfRangeIndex` (all in `ClipMonitorTests`) | Done |
| T-018 | `PrivacyMarkerTests.testConcealedTypeSkippedBeforeAnyDataRead` (asserts `FakePasteboard.dataReadCount == 0`; result carries only the marker name), `PrivacyMarkerTests.testTransientTypeSkipped`, `PrivacyMarkerTests.testAutoGeneratedTypeSkipped`, `PrivacyMarkerTests.testMarkerOnSecondPasteboardItemStillSkips`, `PrivacyMarkerTests.testMarkersNotRemovableFromRules`, `PrivacyMarkerTests.testUnmarkedCopyIsRead` (control) (all in `ClipMonitorTests`) | Done |
| T-019 | `CaptureFilterTests.testIgnoredAppNotRecorded` (F-38 AC1), `CaptureFilterTests.testOtherAppStillRecorded` (F-38 AC1), `CaptureFilterTests.testOnlyListedAppsMode` (F-38 AC3), `CaptureFilterTests.testIgnoredCustomTypeSkipped` (F-39 AC3), `CaptureFilterTests.testEmptyAndWhitespaceTextIgnored` (F-02 AC2, EC-17), `CaptureFilterTests.testPausedSkipsAll` (F-41 AC1 filter), `CaptureFilterTests.testIgnoreNextSkips`, `CaptureFilterTests.testStagesRunInOrder`, `SourceAppTests.testFrontmostAppRecorded` (F-32 AC1), `SourceAppTests.testTrackerFollowsActivationNotifications` (lock-published, read off main), `SourceAppTests.testNSPasteboardSourceOverridesFrontmost` (F-32 AC3), `SourceAppTests.testInstalledAppNameUsesLaunchServices` (all in `ClipMonitorTests`). The content-type stage is a `TODO(T-045)` marker in `CaptureFilter.evaluate`, as the outline says | Done |
| T-020 | `ClipBuilderTests.testPlainTextItem` (F-02 AC1), `ClipBuilderTests.testRTFKeepsRTFAndPlain` (F-03 AC1), `ClipBuilderTests.testHTMLTitleFromPlainText` (F-03 AC2, HTML-only title without fetching, EC-04), `ClipBuilderTests.testPureRTFDerivesPlainTitle` (same hash as RTF + plain, EC-12), `ClipBuilderTests.testImageItemHasThumbnailAndPixelSize` (F-04 AC1, 1200×800 → 400 px PNG), `ClipBuilderTests.testHEICImageKeepsOriginalBytes` (F-04 AC2, PNG > HEIC hash preference), `ClipBuilderTests.testThreeFilesOneItemTitlePlusTwo` (F-05 AC1), `ClipBuilderTests.testSafariURLAndTextProduceOneHash` (F-37 AC2), `ClipBuilderTests.testSearchTextCappedAt100kChars` (NFR-06; hash over the full text), `ClipBuilderTests.testHundredObjectReplacementCharsDoNotHang` (EC-18), `ClipBuilderTests.testHexTextSetsColorHex` (F-06 detection), `ClipBuilderTests.testUnsupportedContentGivesNilAndMetadataIsDropped`; fixtures `Tests/ClipMonitorTests/Fixtures/{bold.rtf,page.html,shot.png,photo.heic}` (all in `ClipMonitorTests`) | Done |
| T-021 | `ClipboardMonitorTests.testRecordsNewCopyAfterOneInterval` (F-01 AC1), `ClipboardMonitorTests.testTwoCopies300msApartAt200msInterval` (F-01 AC3), `ClipboardMonitorTests.testNoReadWhenChangeCountUnchanged` (NFR-03 design: idle tick = one changeCount read), `ClipboardMonitorTests.testSelfWriteTouchesInsteadOfRecording` (EC-25, I-02), `ClipboardMonitorTests.testPauseOnSleepResumeChecksImmediately` (EC-13), `ClipboardMonitorTests.testIntervalChangeRestartsLoop`, `ClipboardMonitorTests.testPollingNeverRunsOnMainThread` (NFR-05, driven from `@MainActor`, `FakePasteboard.mainThreadAccessCount == 0`), `ClipboardMonitorTests.testRuntimeSwitchesAndSkipEvents` (pause, ignore-next, empty text, unsupported, too large, unstable), `ClipboardMonitorTests.testMergeAndEvictionEvents`, `CaptureIntegrationTests.testCopyToOnDiskStoreEndToEnd` (rich text + blob-sized image + merge into an on-disk store, reopened; sources per F-32 AC1/AC3) (all in `ClipMonitorTests`, `ManualClock`, no real sleeps) | Done |
| T-022 | `PrivacyOnDiskTests.testConcealedPayloadNeverWrittenToDisk`, `PrivacyOnDiskTests.testTransientPayloadNeverWrittenToDisk`, `PrivacyOnDiskTests.testAutoGeneratedPayloadNeverWrittenToDisk` (real monitor + `PasteboardService` + on-disk store; > 256 KB payload as plain/RTF/HTML; positive control recorded first and found on disk; after `close()` a byte search of every file incl. `-wal`, `-shm` and `blobs/` finds nothing; no data read), `PrivacyOnDiskTests.testTransientThenFinalCopyCreatesOneItem` (EC-06), `PrivacyOnDiskTests.testSkippedEventCarriesNoContent` (reflection over every event) (all in `ClipMonitorTests`). Mutation check: with the read-layer marker check disabled, all five fail (skip event and zero-data-read assertions); the payload still stays off disk because the type stage's `ignoredTypes` always contains the markers (second layer) | Done |
| T-023 | `ForgetClearedSecretTests.testClearedPasteboardRemovesLastRecordedItemWithin1s` (F-42 AC1 on `ManualClock`: removed at the next 500 ms tick), `ForgetClearedSecretTests.testClearAfterAnotherCopyDoesNotRemoveOlderItem` (I-10: only the item from the immediately preceding external change; a skipped copy in between protects it), `ForgetClearedSecretTests.testOwnClearDoesNotForget` (F-45 self-clear), `ForgetClearedSecretTests.testForgottenItemIsScrubbed` (on-disk store, byte search after `close()`) (all in `ClipMonitorTests`) | Done |
| T-024 | `ExactSearchEngineTests.testCaseInsensitiveSubstring` (F-14 AC1), `ExactSearchEngineTests.testMatchDeepInLongText` (F-14 AC2), `ExactSearchEngineTests.testExactDoesNotFuzzyMatch` (F-15 AC1), `ExactSearchEngineTests.testHighlightsAllOccurrencesInTitle` (UTF-16 offsets, non-overlapping), `ExactSearchEngineTests.testMatchesOCRText`, `ExactSearchEngineTests.testCustomTitleMatches`, `ExactSearchEngineTests.testCancelledSearchThrows`, `SearchIndexTests.testEmptyQueryReturnsAll` (F-14 AC3), `SearchIndexTests.testIndexesFirst100kCharacters` (NFR-06, text and OCR text), `SearchIndexTests.testUpsertAndRemove`, `SearchIndexTests.testNewKeystrokeCancelsPrevious` (gated engine: the superseded search throws `CancellationError`), `SearchIndexTests.testCallerCancellationPropagates`, `SearchIndexTests.testIncrementalNarrowing` (spy engine: extensions search only the previous hits; other mode, Regex, and document changes search everything) (all in `ClipSearchTests`). NFR-02 is design-only here (off-actor engine task, cancellation every 64 docs, narrowing); measured by T-075. Fuzzy, Regex and Mixed map to Exact until T-048/T-049 (`TODO(T-048)`, `TODO(T-049)` in `SearchIndex.standardEngine(for:)`) | Done |
| T-025 | `AccessibilityPermissionTests.testIsTrustedNeverPrompts` (NFR-12: only the non-prompting check is called), `AccessibilityPrompterTests.testPromptPassesPromptOptionTrue` (options are exactly `AXTrustedCheckOptionPrompt: true`), `AccessibilityPrompterTests.testEachReasonPromptsOnce`, `AccessibilityPermissionTests.testRequestSystemPromptGoesThroughThePrompter`, `AccessibilityPermissionTests.testTrustChangesStreamEmitsOnFlip` (`ManualClock`), `AccessibilityPermissionTests.testTrustPollingStopsAtTimeout`, `AccessibilityPermissionTests.testCancellingTheConsumerStopsPolling`, `AccessibilityPermissionTests.testNotificationAuthorizationMapping`, `AccessibilityPermissionTests.testSpyCountsPromptsByReason` (all in `ClipPermissionsTests`); lint `ax_prompt_single_site` clean with `AXIsProcessTrustedWithOptions` only in `ClipPermissions/AccessibilityPrompter.swift` (`scripts/test-lint-rules.sh` still proves the rule fires elsewhere). `SpyAccessibilityPermission` in `ClipTestSupport` | Done |
| T-026 | `PasterTests.testCopyWritesPasteboardOnly` (F-21: every representation written, no trust check, no key event), `PasterTests.testPasteWhenTrustedPostsCommandV` (F-22 AC1: written before the 40 ms delay, one ⌘V after it, layout key code from the resolver), `PasterTests.testPasteWhenUntrustedCopiesAndReturnsNeedsAccessibility` (F-22 AC2, EC-29: copied, `.copiedNeedsAccessibility`, zero prompt requests), `PasterTests.testUntrustedCreatesNoEvent` (poster and layout lookup never reached, no sleep), `PasterTests.testTrustRevokedDuringDelayPostsNothing`, `PasterTests.testPastePlainWritesOnlyPlainText` (F-23 AC1), `PasterTests.testPastePlainKeepsFileURLs` (F-23 AC2, F-05 AC2), `PasterTests.testPasteKeepsRichText` (F-03 AC1 paste side), `PasterTests.testFlagsAreExactlyCommand` (key-down/up `CGEvent`s created but not posted: flags exactly `.maskCommand`), `PasterTests.testPostDelayCancellable`, `PasterTests.testCallerCancellationAbandonsPaste`, `PasterTests.testNewActionSupersedesPendingPaste`, `PasterTests.testPostFailureReportsCopied` (real `PasteboardService` on `FakePasteboard`, `SpyAccessibilityPermission`, `FakeKeyEventPoster`, `FakeKeyCodeResolver`, `ManualClock`); `KeyCodeResolverTests.testQWERTYReturnsANSIV`, `KeyCodeResolverTests.testDvorakQwertyCommandUsesQwertyV` (EC-22), `KeyCodeResolverTests.testAZERTYFindsV`, `KeyCodeResolverTests.testPlainDvorakFindsTheMovedKey` (control: key code 47), `KeyCodeResolverTests.testMissingLayoutFallsBackToANSIV`, `KeyCodeResolverTests.testInvalidLayoutDataFallsBackToANSIV`, `KeyCodeResolverTests.testCurrentLayoutResolvesAKeyCode` (installed system layouts through `KeyboardLayout.installed(inputSourceID:)`) (all in `ClipPasterTests`). No test posts a real `CGEvent`. `ClipPaster` line coverage 94.29% (gate 80%) | Done |
| T-027 | `HotkeyServiceTests.testDefaultTogglePopupIsShiftCommandC` (F-08), `HotkeyServiceTests.testKeyDownEmitsToggleEvent` (down and up), `HotkeyServiceTests.testRebindingReplacesOldShortcut` (F-08 AC3: ⌃⌥V works, ⇧⌘C unregistered), `HotkeyServiceTests.testPastePreviousUnassignedByDefault` (F-10 AC2), `HotkeyServiceTests.testLocalNamesNotRegisteredGlobally` (handlers only on `togglePopup`/`pastePrevious`; local shortcuts stored by the recorder are unregistered at start and on change; local defaults never handed to KeyboardShortcuts), `HotkeyServiceTests.testStopRemovesHandlersAndStartIsIdempotent`, `HotkeyServiceTests.testDocumentedLocalDefaults` (all in `ClipHotkeysTests`, against `FakeHotkeyRegistry`, which models KeyboardShortcuts 2.4 registering every stored shortcut). The `KeyboardShortcutsRegistry` adapter is not unit-tested: exercising it would register real Carbon hotkeys and write the test process defaults; covered by the T-038 composition tests and the manual hotkey checks (T-089) | Done |
| T-028 | `ShortcutConflictDetectorTests.testDetectsSpotlightConflictByName` (F-08 AC4: ⌘Space → "Spotlight: Show Spotlight search"), `ShortcutConflictDetectorTests.testUnknownSymbolicIDUsesGenericName`, `ShortcutConflictDetectorTests.testRegistrationFailureReported` (EC-26: probe says taken; message points to System Settings › Keyboard › Keyboard Shortcuts), `ShortcutConflictDetectorTests.testOwnShortcutNotProbed`, `ShortcutConflictDetectorTests.testOptionOnlyCharacterWarning` (EC-16: ⌥C → "ç", ⌥⇧C → "Ç" on the installed US layout; none with ⌘/⌃; none for ⌥⌫), `ShortcutConflictDetectorTests.testNoConflictForUnusedShortcut`, `ShortcutConflictDetectorTests.testDisabledSymbolicHotkeyIgnored`, `ShortcutConflictDetectorTests.testAppMenuConflict` (ADR-0007 §5b, submenus and ⇧ keys), `ShortcutConflictDetectorTests.testSystemSourceMergesPreferenceIDs` (`CopySymbolicHotKeys` entries named from `com.apple.symbolichotkeys` or known defaults), `ShortcutConflictDetectorTests.testLiveSourcesAreReadable` (all in `ClipHotkeysTests`; symbolic list, menu, Carbon probe and layout injected). The real `CarbonHotkeyProbe` is not called by tests (it would register a hotkey); it is used by the recorder in T-035 | Done |
| T-029 | `LocalShortcutMatcherTests.testArrowAndEmacsNavigation` (F-19 AC3), `LocalShortcutMatcherTests.testPageUpPageDown`, `LocalShortcutMatcherTests.testCommandDigitsQuickSelect` (F-20 AC1; top row, keypad, AZERTY), `LocalShortcutMatcherTests.testOptionDigitPaste` (F-20 AC2), `LocalShortcutMatcherTests.testOptionShiftDigitPlain`, `LocalShortcutMatcherTests.testReturnVariants`, `LocalShortcutMatcherTests.testDefaultDeleteIsOptionBackspace`, `LocalShortcutMatcherTests.testReboundDeleteCommandBackspace` (F-25 AC2), `LocalShortcutMatcherTests.testOptionPTogglesPin` (F-26, plus rebinding and ⌃Space preview), `LocalShortcutMatcherTests.testCommandCommaOpensSettings` (F-33), `LocalShortcutMatcherTests.testEscape` (F-34), `LocalShortcutMatcherTests.testClearChords` (F-43), `LocalShortcutMatcherTests.testFieldEditingChords` (F-17 keys), `LocalShortcutMatcherTests.testCapsLockIgnored` (EC-23), `LocalShortcutMatcherTests.testMarkedTextBypassesReturnAndArrows` (EC-21: every key goes to the IME while composing), `LocalShortcutMatcherTests.testCommandKTriggersPinK`, `LocalShortcutMatcherTests.testPlainKGoesToQuery` (F-28 AC5), `LocalShortcutMatcherTests.testCommandPeriodTriggersPin` (F-28 AC3), `LocalShortcutMatcherTests.testNoneKeyNotTriggered` (F-28 AC4) (matcher side of F-28, ahead of T-057), `LocalShortcutMatcherTests.testNonLatinLayoutUsesANSILetter`, `LocalShortcutMatcherTests.testBindingsFromRegistryFallBackToDefaults`, `LocalShortcutMatcherTests.testModifiersFromEventFlags` (all in `ClipHotkeysTests`); `ActionResolverTests.testDefaultRoles`, `ActionResolverTests.testRoleSwapWhenAutoPasteOn` (F-24 AC1, AC2), `ActionResolverTests.testAlwaysPlainMakesPastePlain` (F-23 AC3) (in `ClipSharedTests`) | Done |

## 5. Self-check record

1. **F-ID coverage:** F-01 … F-68 all present in §1, each with ≥1 T-ID. ✔
2. **NFR coverage:** NFR-01 … NFR-19 all present in §2, each with ≥1 T-ID. ✔
3. **No orphan tasks:** T-001 … T-100 all present in §4 with a reason. ✔
4. **Dependency graph:**
   - Every `Depends on` in `docs/03-tasks.md` names a strictly lower T-ID, so the order T-001 → T-100 is topological and acyclic.
   - M0 has no prerequisites outside M0, and T-001 has none.
   - Cross-milestone edges only point to earlier milestones.
   - Checked order: M0 (T-001–T-008) → M1 (T-009–T-044) → M2 (T-045–T-072) → M3 (T-073–T-084) → M4 (T-085–T-090) → M5 (T-091–T-100). ✔
5. **Swift 6 boundaries:** architecture §5. Every value crossing an actor or main-actor boundary is `Sendable`. Non-Sendable framework objects are confined to one isolation domain. No `@unchecked Sendable` is planned. ✔
6. **Coordinator checks:**
   - Storage ADR weighs F-65 / NFR-13 (ADR-0001). ✔
   - CI on `macos-14` with a macOS 14 deployment target (ADR-0012). ✔
   - M0 tasks are small and concrete. ✔
   - Accessibility prompt rule has its own task and tests (T-039, ADR-0014). ✔
   - Privacy tasks with named tests: T-018, T-022, T-041, T-042, T-043. ✔
   - Each performance budget has a performance-test task: T-074–T-080. ✔
   - Tasks are S/M/L with test-named DoDs. ✔
