import Darwin
import Foundation

/// Monotonic and wall-clock time utilities.
/// Uses `clock_gettime_nsec_np(CLOCK_UPTIME_RAW)` for monotonic intervals (does not advance during system sleep,
/// immune to wall-clock NTP/user jumps, valid only within a single boot session).
public enum OverdriveClock {
    public static let clockName = "CLOCK_UPTIME_RAW"

    public static func monotonicNanoseconds() -> UInt64 {
        clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    }

    public static func wallClockISO8601() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: Date())
    }

    public static func elapsedSeconds(from startNs: UInt64, to endNs: UInt64) throws -> Double {
        guard endNs > startNs else {
            throw OverdriveError.invalidMeasurement("Non-positive monotonic interval (start=\(startNs), end=\(endNs))")
        }
        let deltaNs = endNs - startNs
        let seconds = Double(deltaNs) / 1_000_000_000.0
        guard seconds.isFinite && seconds > 0 else {
            throw OverdriveError.invalidMeasurement("Invalid elapsed seconds")
        }
        return seconds
    }
}
