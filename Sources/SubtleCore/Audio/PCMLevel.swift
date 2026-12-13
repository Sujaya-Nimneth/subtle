import Foundation

/// Root-mean-square helpers for the PCM formats CoreAudio delivers.
///
/// `AVAudioPCMBuffer` exposes float, 16-bit, and 32-bit sample storage
/// depending on the hardware and whether the stream is interleaved. These
/// helpers normalize each representation to the same 0…1 level so VAD and the
/// level meter behave identically for built-in, USB, and Bluetooth inputs.
public enum PCMLevel {

    public static func rootMeanSquare(_ samples: UnsafeBufferPointer<Float>) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum: Double = 0
        for sample in samples {
            let value = Double(sample)
            sum += value * value
        }
        return Float((sum / Double(samples.count)).squareRoot())
    }

    public static func rootMeanSquare(_ samples: UnsafeBufferPointer<Int16>) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum: Double = 0
        for sample in samples {
            let value = Double(sample) / 32_768.0
            sum += value * value
        }
        return Float((sum / Double(samples.count)).squareRoot())
    }

    public static func rootMeanSquare(_ samples: UnsafeBufferPointer<Int32>) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum: Double = 0
        for sample in samples {
            let value = Double(sample) / 2_147_483_648.0
            sum += value * value
        }
        return Float((sum / Double(samples.count)).squareRoot())
    }

    /// Combines per-channel RMS values into one level.
    ///
    /// RMS of RMS is exact when every channel has the same frame count, which
    /// is always true for a single audio buffer.
    public static func combined(_ levels: [Float]) -> Float {
        guard !levels.isEmpty else { return 0 }
        var sum: Double = 0
        for level in levels {
            sum += Double(level) * Double(level)
        }
        return Float((sum / Double(levels.count)).squareRoot())
    }
}
