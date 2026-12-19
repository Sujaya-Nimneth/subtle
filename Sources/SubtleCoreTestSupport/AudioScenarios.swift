import SubtleCore

/// Deterministic scenarios for VAD, transcript assembly, and session rollover.
public enum AudioScenarios {

    // MARK: - Voice activity detection

    public static func vadDetectsSpeechAndSilence() throws {
        let vad = VADDetector()

        var state = vad.process(rms: 0.0001, at: 0)
        try expect(!state.isSpeaking, "quiet input is not speech")
        try expectEqual(state.silenceDuration, 0)

        state = vad.process(rms: 0.05, at: 0.1)
        try expect(state.isSpeaking, "loud input starts speech")
        try expect(state.displayLevel > 0.2, "meter should rise")

        state = vad.process(rms: 0.0001, at: 0.2)
        try expect(state.isSpeaking, "silence grace keeps the speaking state")
        try expectEqual(state.silenceDuration, 0)

        state = vad.process(rms: 0.0001, at: 0.5)
        try expect(!state.isSpeaking, "speech releases after the grace period")
        try expect(abs(state.silenceDuration - 0.4) < 0.001, "silence duration tracks the last speech")
    }

    public static func vadSensitivityChangesThreshold() throws {
        var lowConfiguration = VADConfiguration()
        lowConfiguration.sensitivity = 0
        let low = VADDetector(configuration: lowConfiguration)
        let lowState = low.process(rms: 0.015, at: 0.1)
        try expect(!lowState.isSpeaking, "low sensitivity rejects a borderline level")

        var highConfiguration = VADConfiguration()
        highConfiguration.sensitivity = 1
        let high = VADDetector(configuration: highConfiguration)
        let highState = high.process(rms: 0.015, at: 0.1)
        try expect(highState.isSpeaking, "high sensitivity accepts a borderline level")
    }

    public static func vadSmoothsLevelAndResets() throws {
        let vad = VADDetector()
        _ = vad.process(rms: 0.2, at: 0)
        let loud = vad.process(rms: 0.2, at: 0.05)
        try expect(loud.smoothedRMS > 0)

        let quiet = vad.process(rms: 0, at: 0.3)
        try expect(quiet.smoothedRMS < loud.smoothedRMS, "level should fall on release")

        vad.reset()
        try expect(!vad.isSpeaking)
        try expectEqual(vad.smoothedRMS, 0)
        try expect(vad.lastSpeechTime == nil)
    }

    // MARK: - PCM levels

    public static func pcmRootMeanSquareHandlesFormats() throws {
        let floats: [Float] = [0.5, -0.5, 0.5, -0.5]
        let floatLevel = floats.withUnsafeBufferPointer { PCMLevel.rootMeanSquare($0) }
        try expect(abs(floatLevel - 0.5) < 0.0001, "float RMS")

        let silence = [Float](repeating: 0, count: 16)
        let silenceLevel = silence.withUnsafeBufferPointer { PCMLevel.rootMeanSquare($0) }
        try expectEqual(silenceLevel, 0, "silent float buffer")

        let empty: [Float] = []
        let emptyLevel = empty.withUnsafeBufferPointer { PCMLevel.rootMeanSquare($0) }
        try expectEqual(emptyLevel, 0, "empty buffer")

        let int16Samples: [Int16] = [16_384, -16_384, 16_384, -16_384]
        let int16Level = int16Samples.withUnsafeBufferPointer { PCMLevel.rootMeanSquare($0) }
        try expect(abs(int16Level - 0.5) < 0.001, "int16 RMS")

        let int32Samples: [Int32] = [1_073_741_824, -1_073_741_824]
        let int32Level = int32Samples.withUnsafeBufferPointer { PCMLevel.rootMeanSquare($0) }
        try expect(abs(int32Level - 0.5) < 0.001, "int32 RMS")

        try expectEqual(PCMLevel.combined([]), 0, "no channels")
        try expect(abs(PCMLevel.combined([0.5, 0.5]) - 0.5) < 0.0001, "combined channels")
        try expect(abs(PCMLevel.combined([0.0, 0.5]) - 0.3535) < 0.001, "uneven channels")
    }

    // MARK: - Transcript assembly

    public static func transcriptMergeRemovesOverlap() throws {
        try expectEqual(
            TranscriptAssembler.merge("hello world", "world again"),
            "hello world again"
        )
        try expectEqual(
            TranscriptAssembler.merge("one two three", "two three four"),
            "one two three four"
        )
        try expectEqual(TranscriptAssembler.merge("hello", "hello"), "hello")
        try expectEqual(TranscriptAssembler.merge("", "new words"), "new words")
        try expectEqual(TranscriptAssembler.merge("old words", ""), "old words")
        try expectEqual(
            TranscriptAssembler.merge("Hello world.", "WORLD again"),
            "Hello world. again",
            "overlap comparison ignores case and punctuation"
        )
        try expectEqual(TranscriptAssembler.merge("a b c", "b c"), "a b c")
    }

    public static func transcriptAssemblerTracksSessions() throws {
        var assembler = TranscriptAssembler()

        assembler.updateCurrent("one two")
        try expectEqual(assembler.fullTranscript, "one two")

        assembler.commitCurrent()
        try expectEqual(assembler.fullTranscript, "one two")

        assembler.updateCurrent("two three")
        try expectEqual(assembler.fullTranscript, "one two three")

        assembler.appendFinal("three four")
        try expectEqual(assembler.fullTranscript, "one two three four")

        assembler.reset()
        try expect(assembler.isEmpty)
        try expectEqual(assembler.fullTranscript, "")
    }

    /// Reproduces the rollover handoff: the retiring task keeps reporting
    /// during the overlap while the replacement task is already streaming.
    /// Trailing words must survive without duplicating the boundary.
    public static func transcriptAssemblerHandsOffOverlapTail() throws {
        var assembler = TranscriptAssembler()

        // The old session had committed everything it reported at rollover.
        assembler.updateCurrent("one two three")
        assembler.commitCurrent()

        // During the overlap the old task reports its final cumulative text
        // and the new task begins with a boundary re-recognition.
        assembler.updatePendingTail("one two three four")
        assembler.updateCurrent("three four five")
        try expectEqual(
            assembler.fullTranscript,
            "one two three four five",
            "pending tail fills the boundary without duplicating overlap"
        )
        try expectEqual(assembler.committedText, "one two three")

        // A later cumulative update from the retiring task replaces the tail.
        assembler.updatePendingTail("one two three four five")
        try expectEqual(assembler.fullTranscript, "one two three four five")

        // Committing the tail before the old task is cancelled keeps it.
        assembler.commitPendingTail()
        try expect(assembler.pendingTail.isEmpty)
        try expectEqual(assembler.fullTranscript, "one two three four five")

        assembler.updateCurrent("four five six")
        try expectEqual(assembler.fullTranscript, "one two three four five six")

        assembler.commitCurrent()
        try expectEqual(assembler.committedText, "one two three four five six")
        try expectEqual(assembler.fullTranscript, "one two three four five six")
    }

    public static func transcriptAssemblerClearsPendingTail() throws {
        var assembler = TranscriptAssembler()

        assembler.updatePendingTail("only a tail")
        try expect(!assembler.isEmpty, "a pending tail counts as transcript content")
        try expectEqual(assembler.fullTranscript, "only a tail")

        assembler.updateCurrent("one two")
        assembler.commitCurrent()
        assembler.updatePendingTail("two three")
        assembler.updateCurrent("three four")
        try expectEqual(assembler.fullTranscript, "one two three four")

        assembler.clearPendingTail()
        try expectEqual(
            assembler.fullTranscript,
            "one two three four",
            "the new session's current segment still covers the boundary"
        )

        assembler.updateCurrent("")
        try expectEqual(assembler.fullTranscript, "one two")

        assembler.updatePendingTail("two three")
        assembler.reset()
        try expect(assembler.isEmpty)
        try expect(assembler.pendingTail.isEmpty)
        try expectEqual(assembler.fullTranscript, "")
    }

    public static func extendedTranscript() throws {
        // An hour at 130 WPM, with partial results and a repeated word at each handoff.
        let words = (0..<7800).map { "token\($0)" }
        var assembler = TranscriptAssembler(committedSegments: ["token0"])
        var expected = "token0"
        for start in stride(from: 0, to: 7800, by: 100) {
            let segment = words[start...].prefix(101)
            assembler.updateCurrent(segment.prefix(3).joined(separator: " "))
            try expectEqual(assembler.fullTranscript, expected + " " + segment.dropFirst().prefix(2).joined(separator: " "))
            assembler.appendFinal(segment.joined(separator: " "))
            expected += " " + segment.dropFirst().joined(separator: " ")
            try expectEqual(assembler.committedText, expected)
        }
        let restored = TranscriptAssembler(committedSegments: assembler.committedSegments)
        try expectEqual(restored, assembler)
        assembler.reset()
        try expectEqual(assembler, TranscriptAssembler())
    }

    // MARK: - Rollover planning

    public static func rolloverPlannerUsesAgeAndPauses() throws {
        let planner = SpeechSessionPlanner()
        planner.beginSession(at: 0)

        try expect(planner.shouldRollOver(at: 40, silenceDuration: 0) == nil)
        try expect(planner.shouldRollOver(at: 46, silenceDuration: 0) == .maximumAge)
        try expect(planner.shouldRollOver(at: 35, silenceDuration: 0.5) == .microPause)
        try expect(planner.shouldRollOver(at: 30, silenceDuration: 0.5) == nil)
        try expect(abs(planner.sessionAge(at: 10) - 10) < 0.001)

        planner.reset()
        try expect(planner.shouldRollOver(at: 100, silenceDuration: 1) == nil)
    }

    public static func rolloverPolicyIsConfigurable() throws {
        let policy = SpeechSessionPolicy(
            rolloverInterval: 50,
            minimumAgeForSilenceRollover: 45,
            silenceThreshold: 0.6
        )
        let planner = SpeechSessionPlanner(policy: policy)
        planner.beginSession(at: 0)

        try expect(planner.shouldRollOver(at: 44, silenceDuration: 0.5) == nil)
        try expect(planner.shouldRollOver(at: 45, silenceDuration: 0.6) == .microPause)
        try expect(planner.shouldRollOver(at: 50, silenceDuration: 0) == .maximumAge)
    }

    public static func rolloverDefaultsStayInSafeWindow() throws {
        let policy = SpeechSessionPolicy()
        try expect(
            policy.rolloverInterval >= 45 && policy.rolloverInterval <= 50,
            "rollover must happen before Apple's ~60-second degradation"
        )
        try expect(policy.minimumAgeForSilenceRollover < policy.rolloverInterval)
    }
}
