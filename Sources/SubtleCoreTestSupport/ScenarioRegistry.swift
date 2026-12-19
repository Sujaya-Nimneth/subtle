/// One named behavioral check, runnable without any test framework.
public struct VerificationScenario {
    public let name: String
    public let run: () throws -> Void

    public init(name: String, run: @escaping () throws -> Void) {
        self.name = name
        self.run = run
    }
}

/// The complete set of behavioral checks.
///
/// The XCTest suite and the `SubtleVerification` command-line runner both call
/// the same scenario functions, so local verification and CI exercise identical
/// behavior. The registry is also convenient for replaying a single check from
/// a debug build.
public enum ScenarioRegistry {
    public static let all: [VerificationScenario] = [
        // Metadata
        VerificationScenario(name: "Metadata/version", run: ModelsScenarios.metadata),
        VerificationScenario(name: "Models/legacyAndSelection", run: ModelsScenarios.legacyAndSelection),
        VerificationScenario(name: "Models/malformedSettings", run: ModelsScenarios.malformedSettings),
        VerificationScenario(name: "Alignment/unicodeRevisions", run: AlignmentScenarios.unicodeRevisions),

        // Tokenizer
        VerificationScenario(name: "Tokenizer/plainText", run: TokenizerScenarios.tokenizesPlainText),
        VerificationScenario(name: "Tokenizer/normalization", run: TokenizerScenarios.normalizesCaseDiacriticsAndPunctuation),
        VerificationScenario(name: "Tokenizer/hyphenatedWords", run: TokenizerScenarios.handlesHyphenatedAndSlashedWords),
        VerificationScenario(name: "Tokenizer/apostrophes", run: TokenizerScenarios.preservesApostrophesInsideWords),
        VerificationScenario(name: "Tokenizer/emptyScript", run: TokenizerScenarios.handlesEmptyAndWhitespaceScripts),
        VerificationScenario(name: "Tokenizer/stageDirections", run: TokenizerScenarios.excludesStageDirections),
        VerificationScenario(name: "Tokenizer/lowercaseCues", run: TokenizerScenarios.acceptsLowercaseKnownCues),
        VerificationScenario(name: "Tokenizer/comments", run: TokenizerScenarios.excludesLineComments),
        VerificationScenario(name: "Tokenizer/urlsAreNotComments", run: TokenizerScenarios.doesNotTreatURLsAsComments),
        VerificationScenario(name: "Tokenizer/urlThenComment", run: TokenizerScenarios.recognizesCommentsAfterURLs),
        VerificationScenario(name: "Tokenizer/markdownHeaders", run: TokenizerScenarios.excludesMarkdownHeaders),
        VerificationScenario(name: "Tokenizer/hashWithoutSpace", run: TokenizerScenarios.hashWithoutSpaceIsNotAHeader),
        VerificationScenario(name: "Tokenizer/numbers", run: TokenizerScenarios.expandsNumbers),
        VerificationScenario(name: "Tokenizer/currency", run: TokenizerScenarios.expandsCurrency),
        VerificationScenario(name: "Tokenizer/percentages", run: TokenizerScenarios.expandsPercentages),
        VerificationScenario(name: "Tokenizer/ordinals", run: TokenizerScenarios.expandsOrdinals),
        VerificationScenario(name: "Tokenizer/times", run: TokenizerScenarios.expandsTimes),
        VerificationScenario(name: "Tokenizer/meridiemTimes", run: TokenizerScenarios.expandsMeridiemTimesConsistently),
        VerificationScenario(name: "Tokenizer/groupedNumbersAndDecimals", run: TokenizerScenarios.expandsGroupedNumbersAndDecimals),
        VerificationScenario(name: "Tokenizer/abbreviations", run: TokenizerScenarios.expandsAbbreviations),
        VerificationScenario(name: "Tokenizer/numberFormatterReuse", run: TokenizerScenarios.reusesNumberFormatterAcrossCalls),
        VerificationScenario(name: "Tokenizer/paragraphs", run: TokenizerScenarios.tracksParagraphs),
        VerificationScenario(name: "Tokenizer/sourceRanges", run: TokenizerScenarios.preservesSourceRanges),
        VerificationScenario(name: "Tokenizer/expandedRanges", run: TokenizerScenarios.expandedTokensShareSourceRange),
        VerificationScenario(name: "Tokenizer/stopWordsAndFillers", run: TokenizerScenarios.marksStopWordsAndFillers),
        VerificationScenario(name: "Tokenizer/unicode", run: TokenizerScenarios.handlesUnicodeScriptsWithoutCrashing),

        // Alignment
        VerificationScenario(name: "Alignment/levenshtein", run: AlignmentScenarios.computesLevenshteinDistance),
        VerificationScenario(name: "Alignment/soundex", run: AlignmentScenarios.computesSoundexCodes),
        VerificationScenario(name: "Alignment/similarity", run: AlignmentScenarios.scoresSimilarity),
        VerificationScenario(name: "Alignment/normalReading", run: AlignmentScenarios.followsNormalReading),
        VerificationScenario(name: "Alignment/partialStreaming", run: AlignmentScenarios.handlesPartialStreamingWords),
        VerificationScenario(name: "Alignment/stutters", run: AlignmentScenarios.handlesRepeatedWordsAndStutters),
        VerificationScenario(name: "Alignment/fillers", run: AlignmentScenarios.ignoresFillerWords),
        VerificationScenario(name: "Alignment/fillerInScript", run: AlignmentScenarios.matchesFillerThatIsInTheScript),
        VerificationScenario(name: "Alignment/repeatedScriptWords", run: AlignmentScenarios.handlesRepeatedScriptWords),
        VerificationScenario(name: "Alignment/skippedSentence", run: AlignmentScenarios.jumpsOverSkippedSentenceOnUniqueWord),
        VerificationScenario(name: "Alignment/guardedJump", run: AlignmentScenarios.guardsJumpUntilSequentiallyConfirmed),
        VerificationScenario(name: "Alignment/jumpCancel", run: AlignmentScenarios.cancelsGuardedJumpWhenSpeakerContinues),
        VerificationScenario(name: "Alignment/stopWordJump", run: AlignmentScenarios.stopWordsCannotJumpAlone),
        VerificationScenario(name: "Alignment/smallStopWordSkip", run: AlignmentScenarios.smallStopWordSkipsAreAlsoGuarded),
        VerificationScenario(name: "Alignment/smallContentSkip", run: AlignmentScenarios.allowsSmallContentWordSkip),
        VerificationScenario(name: "Alignment/noBackward", run: AlignmentScenarios.neverMovesCursorBackward),
        VerificationScenario(name: "Alignment/adLibHold", run: AlignmentScenarios.holdsDuringAdLibAndRelocks),
        VerificationScenario(name: "Alignment/homophones", run: AlignmentScenarios.matchesHomophones),
        VerificationScenario(name: "Alignment/misheardSuffix", run: AlignmentScenarios.matchesMisheardSuffixes),
        VerificationScenario(name: "Alignment/spokenNumbers", run: AlignmentScenarios.alignsSpokenNumbersAndCurrency),
        VerificationScenario(name: "Alignment/cuesSkipped", run: AlignmentScenarios.skipsNonSpokenCues),
        VerificationScenario(name: "Alignment/transcriptTokenization", run: AlignmentScenarios.tokenizesTranscriptsLikeScripts),
        VerificationScenario(name: "Alignment/meridiemTranscript", run: AlignmentScenarios.keepsMeridiemTimesTogetherInTranscripts),
        VerificationScenario(name: "Alignment/rollover", run: AlignmentScenarios.preservesCursorAcrossRecognitionRollover),
        VerificationScenario(name: "Alignment/emptyTranscript", run: AlignmentScenarios.emptyTranscriptStartsAFreshSession),
        VerificationScenario(name: "Alignment/revisions", run: AlignmentScenarios.revisionsDoNotDoubleAdvance),
        VerificationScenario(name: "Alignment/punctuationRevisions", run: AlignmentScenarios.punctuationRevisionsDoNotReplay),
        VerificationScenario(name: "Alignment/deepRevisionGuard", run: AlignmentScenarios.deepRevisionDoesNotReplayTranscript),
        VerificationScenario(name: "Alignment/transcriptSync", run: AlignmentScenarios.synchronizeTranscriptSkipsOldSpeech),
        VerificationScenario(name: "Alignment/resetAndNudge", run: AlignmentScenarios.resetsAndNudges),
        VerificationScenario(name: "Alignment/emptyScript", run: AlignmentScenarios.handlesEmptyScript),
        VerificationScenario(name: "Alignment/afterEnd", run: AlignmentScenarios.ignoresWordsAfterTheEnd),
        VerificationScenario(name: "Alignment/clampedCursor", run: AlignmentScenarios.clampsManualCursor),

        // Models and persistence
        VerificationScenario(name: "Models/scriptStatistics", run: ModelsScenarios.scriptStatistics),
        VerificationScenario(name: "Models/scriptStatisticsFormatting", run: ModelsScenarios.scriptStatisticsFormatting),
        VerificationScenario(name: "Models/libraryCRUD", run: ModelsScenarios.libraryCRUD),
        VerificationScenario(name: "Models/libraryTimestamp", run: ModelsScenarios.libraryUpdateTimestamp),
        VerificationScenario(name: "Models/libraryRoundTrip", run: ModelsScenarios.libraryPersistenceRoundTrip),
        VerificationScenario(name: "Models/libraryCorruptRecovery", run: ModelsScenarios.libraryCorruptedFileRecovery),
        VerificationScenario(name: "Models/libraryDefaultContent", run: ModelsScenarios.libraryDefaultContent),
        VerificationScenario(name: "Models/libraryImport", run: ModelsScenarios.libraryImport),
        VerificationScenario(name: "Models/settingsDefaults", run: ModelsScenarios.settingsDefaults),
        VerificationScenario(name: "Models/settingsRoundTrip", run: ModelsScenarios.settingsRoundTrip),
        VerificationScenario(name: "Models/settingsPartialDecode", run: ModelsScenarios.settingsPartialDecode),
        VerificationScenario(name: "Models/settingsUnknownMode", run: ModelsScenarios.settingsUnknownModeFallsBack),
        VerificationScenario(name: "Models/settingsClamping", run: ModelsScenarios.settingsClamping),
        VerificationScenario(name: "Models/hotkeyCodable", run: ModelsScenarios.hotkeyCodableAndDisplay),

        // Notch geometry
        VerificationScenario(name: "Geometry/notch", run: NotchGeometryScenarios.notchLayout),
        VerificationScenario(name: "Geometry/fallback", run: NotchGeometryScenarios.fallbackLayout),
        VerificationScenario(name: "Geometry/notchWithoutSafeArea", run: NotchGeometryScenarios.notchWithoutSafeArea),
        VerificationScenario(name: "Geometry/notchHeightCap", run: NotchGeometryScenarios.notchHeightIsCapped),
        VerificationScenario(name: "Geometry/notchContentWidth", run: NotchGeometryScenarios.notchWidensForNarrowContent),
        VerificationScenario(name: "Geometry/narrowScreen", run: NotchGeometryScenarios.narrowScreenClampsWidthAndHeight),
        VerificationScenario(name: "Geometry/shortScreen", run: NotchGeometryScenarios.heightClampsOnShortScreen),
        VerificationScenario(name: "Geometry/secondaryScreen", run: NotchGeometryScenarios.secondaryScreenUsesGlobalOrigin),
        VerificationScenario(name: "Geometry/invalidAuxAreas", run: NotchGeometryScenarios.invalidAuxiliaryAreasFallBack),
        VerificationScenario(name: "Geometry/veryNarrowScreen", run: NotchGeometryScenarios.veryNarrowScreenKeepsOverlayOnScreen),
        VerificationScenario(name: "Geometry/menuBarInset", run: NotchGeometryScenarios.menuBarHeightWinsOverNotchInset),

        // Audio logic
        VerificationScenario(name: "Audio/vadSpeech", run: AudioScenarios.vadDetectsSpeechAndSilence),
        VerificationScenario(name: "Audio/vadSensitivity", run: AudioScenarios.vadSensitivityChangesThreshold),
        VerificationScenario(name: "Audio/vadSmoothing", run: AudioScenarios.vadSmoothsLevelAndResets),
        VerificationScenario(name: "Audio/pcmLevels", run: AudioScenarios.pcmRootMeanSquareHandlesFormats),
        VerificationScenario(name: "Audio/transcriptMerge", run: AudioScenarios.transcriptMergeRemovesOverlap),
        VerificationScenario(name: "Audio/transcriptSessions", run: AudioScenarios.transcriptAssemblerTracksSessions),
        VerificationScenario(name: "Audio/transcriptTailHandoff", run: AudioScenarios.transcriptAssemblerHandsOffOverlapTail),
        VerificationScenario(name: "Audio/transcriptTailReset", run: AudioScenarios.transcriptAssemblerClearsPendingTail),
        VerificationScenario(name: "Audio/extendedTranscript", run: AudioScenarios.extendedTranscript),
        VerificationScenario(name: "Audio/rolloverAge", run: AudioScenarios.rolloverPlannerUsesAgeAndPauses),
        VerificationScenario(name: "Audio/rolloverPolicy", run: AudioScenarios.rolloverPolicyIsConfigurable),
        VerificationScenario(name: "Audio/rolloverDefaults", run: AudioScenarios.rolloverDefaultsStayInSafeWindow),

        // Interaction models
        VerificationScenario(name: "Interaction/scrollConverges", run: InteractionScenarios.smoothScrollConverges),
        VerificationScenario(name: "Interaction/scrollSnap", run: InteractionScenarios.smoothScrollSnaps),
        VerificationScenario(name: "Interaction/scrollResponsiveness", run: InteractionScenarios.smoothScrollResponsiveness),
        VerificationScenario(name: "Interaction/scrollClampsDelta", run: InteractionScenarios.smoothScrollClampsDelta),
        VerificationScenario(name: "Interaction/autoAdvanceWords", run: InteractionScenarios.autoAdvanceAccumulatesWords),
        VerificationScenario(name: "Interaction/autoAdvanceInactive", run: InteractionScenarios.autoAdvanceIgnoresInactiveTime),
        VerificationScenario(name: "Interaction/autoAdvanceRemainder", run: InteractionScenarios.autoAdvanceCarriesRemainder),
        VerificationScenario(name: "Interaction/autoAdvanceStall", run: InteractionScenarios.autoAdvanceClampsLongStalls),
        VerificationScenario(name: "Interaction/autoAdvanceZeroWPM", run: InteractionScenarios.autoAdvanceZeroWPM)
    ]
}
