import Foundation

/// Checked numerical and physical unit conversions.
public enum UnitConverter {
    public static func pagesToBytes(pages: UInt64, pageSize: UInt64) throws -> UInt64 {
        guard pageSize > 0 else {
            throw OverdriveError.invalidMeasurement("Page size must be positive")
        }
        let (product, overflow) = pages.multipliedReportingOverflow(by: pageSize)
        guard !overflow else {
            throw OverdriveError.counterOverflow("Page-to-byte multiplication overflow (pages=\(pages), pageSize=\(pageSize))")
        }
        return product
    }

    public static func bytesToMegabytes(_ bytes: UInt64) -> Double {
        Double(bytes) / 1_048_576.0
    }

    public static func nanosecondsToSeconds(_ ns: UInt64) -> Double {
        Double(ns) / 1_000_000_000.0
    }

    public static func millisecondsToSeconds(_ ms: Double) throws -> Double {
        guard ms.isFinite && ms > 0 else {
            throw OverdriveError.invalidMeasurement("Milliseconds must be finite and positive")
        }
        return ms / 1000.0
    }

    public static func energyToWatts(rawDelta: Int64, unitLabel: String, elapsedSeconds: Double) throws -> Double {
        guard elapsedSeconds.isFinite && elapsedSeconds > 0 else {
            throw OverdriveError.invalidMeasurement("Elapsed time must be finite and positive")
        }
        guard rawDelta != Int64.min && rawDelta >= 0 else {
            throw OverdriveError.invalidMeasurement("Invalid energy delta: \(rawDelta)")
        }
        let divisor: Double
        switch unitLabel.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "J":
            divisor = 1.0
        case "mJ":
            divisor = 1_000.0
        case "uJ":
            divisor = 1_000_000.0
        case "nJ":
            divisor = 1_000_000_000.0
        default:
            throw OverdriveError.invalidMeasurement("Unsupported energy unit: '\(unitLabel)'")
        }
        let watts = Double(rawDelta) / (divisor * elapsedSeconds)
        guard watts.isFinite else {
            throw OverdriveError.invalidMeasurement("Non-finite watts calculation")
        }
        return watts
    }
}
