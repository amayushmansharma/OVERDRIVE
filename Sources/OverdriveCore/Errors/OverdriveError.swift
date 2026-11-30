import Foundation

/// Predictable CLI exit codes defined in the Phase 2 contract.
public enum OverdriveExitCode: Int32, Sendable {
    case success = 0
    case invalidArgument = 2
    case unsupportedPlatformOrCapability = 3
    case inputOrPermissionError = 4
    case invalidOrIncompleteBenchmark = 5
    case runtimeProviderFailure = 6
    case outputSerializationFailure = 7
    case interrupted = 130
}

/// Structured error categories for all OVERDRIVE subsystems.
public enum OverdriveError: Error, Sendable, Equatable, CustomStringConvertible {
    case invalidArgument(String)
    case unsupportedPlatform(String)
    case unsupportedCapability(String)
    case permissionDenied(String)
    case nativeAPIFailure(api: String, code: Int32, detail: String)
    case invalidNativeResponse(api: String, detail: String)
    case insufficientSamples(String)
    case invalidMeasurement(String)
    case counterReset(String)
    case counterOverflow(String)
    case processDisappeared(pid: Int32)
    case processIdentityChanged(pid: Int32)
    case malformedBenchmark(String)
    case incompleteBenchmark(String)
    case unsupportedSchema(String)
    case inconsistentBenchmark(String)
    case fileChangedDuringParsing(String)
    case outputSerializationFailure(String)
    case cancelled

    public var exitCode: OverdriveExitCode {
        switch self {
        case .invalidArgument:
            return .invalidArgument
        case .unsupportedPlatform, .unsupportedCapability:
            return .unsupportedPlatformOrCapability
        case .permissionDenied:
            return .inputOrPermissionError
        case .malformedBenchmark, .incompleteBenchmark, .unsupportedSchema, .inconsistentBenchmark, .fileChangedDuringParsing:
            return .invalidOrIncompleteBenchmark
        case .outputSerializationFailure:
            return .outputSerializationFailure
        case .cancelled:
            return .interrupted
        case .nativeAPIFailure, .invalidNativeResponse, .insufficientSamples,
             .invalidMeasurement, .counterReset, .counterOverflow,
             .processDisappeared, .processIdentityChanged:
            return .runtimeProviderFailure
        }
    }

    public var category: String {
        switch self {
        case .invalidArgument: return "invalid_argument"
        case .unsupportedPlatform: return "unsupported_platform"
        case .unsupportedCapability: return "unsupported_capability"
        case .permissionDenied: return "permission_denied"
        case .nativeAPIFailure: return "native_api_failure"
        case .invalidNativeResponse: return "invalid_native_response"
        case .insufficientSamples: return "insufficient_samples"
        case .invalidMeasurement: return "invalid_measurement"
        case .counterReset: return "counter_reset"
        case .counterOverflow: return "counter_overflow"
        case .processDisappeared: return "process_disappeared"
        case .processIdentityChanged: return "process_identity_changed"
        case .malformedBenchmark: return "malformed_benchmark"
        case .incompleteBenchmark: return "incomplete_benchmark"
        case .unsupportedSchema: return "unsupported_schema"
        case .inconsistentBenchmark: return "inconsistent_benchmark"
        case .fileChangedDuringParsing: return "file_changed_during_parsing"
        case .outputSerializationFailure: return "output_serialization_failure"
        case .cancelled: return "cancellation"
        }
    }

    public var description: String {
        switch self {
        case .invalidArgument(let m): return "Invalid argument: \(m)"
        case .unsupportedPlatform(let m): return "Unsupported platform: \(m)"
        case .unsupportedCapability(let m): return "Unsupported capability: \(m)"
        case .permissionDenied(let m): return "Permission denied: \(m)"
        case .nativeAPIFailure(let api, let code, let detail): return "Native API failure (\(api), code \(code)): \(detail)"
        case .invalidNativeResponse(let api, let detail): return "Invalid native response (\(api)): \(detail)"
        case .insufficientSamples(let m): return "Insufficient samples: \(m)"
        case .invalidMeasurement(let m): return "Invalid measurement: \(m)"
        case .counterReset(let m): return "Counter reset: \(m)"
        case .counterOverflow(let m): return "Counter overflow: \(m)"
        case .processDisappeared(let pid): return "Process disappeared (pid=\(pid))"
        case .processIdentityChanged(let pid): return "Process identity changed / PID reused (pid=\(pid))"
        case .malformedBenchmark(let m): return "Malformed benchmark: \(m)"
        case .incompleteBenchmark(let m): return "Incomplete benchmark: \(m)"
        case .unsupportedSchema(let m): return "Unsupported schema: \(m)"
        case .inconsistentBenchmark(let m): return "Inconsistent benchmark: \(m)"
        case .fileChangedDuringParsing(let m): return "File changed during parsing: \(m)"
        case .outputSerializationFailure(let m): return "Output serialization failure: \(m)"
        case .cancelled: return "Operation cancelled"
        }
    }
}
