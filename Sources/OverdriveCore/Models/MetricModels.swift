import Foundation

public enum OverdriveVersion {
    public static let version = "0.1.0-alpha.1"
    public static let telemetrySchemaVersion = "1.0.0"
    public static let benchmarkSchemaVersion = "1.0.0"
}

/// Explicit physical or logical unit identifiers.
public enum MetricUnit: String, Codable, Sendable, Equatable {
    case bytes = "bytes"
    case seconds = "seconds"
    case milliseconds = "milliseconds"
    case nanoseconds = "nanoseconds"
    case percentOneCore = "percent_one_core"
    case percentTotalCapacity = "percent_total_capacity"
    case watts = "watts"
    case joules = "joules"
    case framesPerSecond = "fps"
    case frameCount = "frame_count"
    case ratio = "ratio"
    case categoricalState = "categorical_state"
    case count = "count"
    case none = "none"
}

/// Explicit runtime availability states. Never encode unavailable data as zero.
public enum MetricAvailability: String, Codable, Sendable, Equatable {
    case available = "available"
    case unavailable = "unavailable"
    case unsupported = "unsupported"
    case disabled = "disabled"
    case permissionDenied = "permission_denied"
    case insufficientSamples = "insufficient_samples"
    case stale = "stale"
    case invalidMeasurement = "invalid_measurement"
    case experimental = "experimental"
}

/// Validation status kept strictly separate from runtime availability.
public enum ValidationStatus: String, Codable, Sendable, Equatable {
    case verifiedPublicAPI = "verified_public_api"
    case referenceCrossValidatedAtIdle = "reference_cross_validated_at_idle"
    case experimentalUnvalidated = "experimental_unvalidated"
    case notMeasured = "not_measured"
    case unsupported = "unsupported"
    case excluded = "excluded"
}

/// Strongly-typed metric value preventing non-finite numbers from ever entering the model.
public enum MetricValue: Codable, Sendable, Equatable {
    case double(Double)
    case integer(Int64)
    case string(String)
    case boolean(Bool)

    public init?(finiteDouble value: Double) {
        guard value.isFinite else { return nil }
        self = .double(value)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let b = try? container.decode(Bool.self) {
            self = .boolean(b)
        } else if let i = try? container.decode(Int64.self) {
            self = .integer(i)
        } else if let d = try? container.decode(Double.self) {
            guard d.isFinite else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Non-finite Double not allowed")
            }
            self = .double(d)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported MetricValue")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .double(let d):
            guard d.isFinite else {
                throw OverdriveError.outputSerializationFailure("Attempted to encode non-finite Double: \(d)")
            }
            try container.encode(d)
        case .integer(let i):
            try container.encode(i)
        case .string(let s):
            try container.encode(s)
        case .boolean(let b):
            try container.encode(b)
        }
    }
}

/// Versioned metric observation matching Section 11 schema.
public struct MetricSample: Codable, Sendable, Equatable {
    public let metric: String
    public let value: MetricValue?
    public let unit: MetricUnit
    public let availability: MetricAvailability
    public let source: String
    public let timestampMonotonicNs: UInt64
    public let intervalSeconds: Double?
    public let validationStatus: ValidationStatus
    public let failureReason: String?

    enum CodingKeys: String, CodingKey {
        case metric
        case value
        case unit
        case availability
        case source
        case timestampMonotonicNs = "timestamp_monotonic_ns"
        case intervalSeconds = "interval_s"
        case validationStatus = "validation_status"
        case failureReason = "failure_reason"
    }

    public init(
        metric: String,
        value: MetricValue?,
        unit: MetricUnit,
        availability: MetricAvailability,
        source: String,
        timestampMonotonicNs: UInt64,
        intervalSeconds: Double? = nil,
        validationStatus: ValidationStatus,
        failureReason: String? = nil
    ) {
        self.metric = metric
        if let iv = intervalSeconds, !iv.isFinite {
            self.intervalSeconds = nil
        } else {
            self.intervalSeconds = intervalSeconds
        }
        self.value = value
        self.unit = unit
        self.availability = availability
        self.source = source
        self.timestampMonotonicNs = timestampMonotonicNs
        self.validationStatus = validationStatus
        self.failureReason = failureReason
    }

    /// Explicit encode ensuring `value: null` and `interval_s: null` / `failure_reason: null` are preserved deterministically.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(metric, forKey: .metric)
        try container.encode(value, forKey: .value)
        try container.encode(unit, forKey: .unit)
        try container.encode(availability, forKey: .availability)
        try container.encode(source, forKey: .source)
        try container.encode(timestampMonotonicNs, forKey: .timestampMonotonicNs)
        try container.encode(intervalSeconds, forKey: .intervalSeconds)
        try container.encode(validationStatus, forKey: .validationStatus)
        try container.encode(failureReason, forKey: .failureReason)
    }

    public static func unavailable(
        metric: String,
        unit: MetricUnit,
        availability: MetricAvailability = .unavailable,
        source: String,
        timestampMonotonicNs: UInt64,
        intervalSeconds: Double? = nil,
        validationStatus: ValidationStatus = .notMeasured,
        reason: String
    ) -> MetricSample {
        MetricSample(
            metric: metric,
            value: nil,
            unit: unit,
            availability: availability,
            source: source,
            timestampMonotonicNs: timestampMonotonicNs,
            intervalSeconds: intervalSeconds,
            validationStatus: validationStatus,
            failureReason: reason
        )
    }
}
