import Foundation
import OverdriveCore
import OverdriveNativeBridge

public enum ProcessSamplingTarget: Sendable, Equatable {
    case selfProcess
    case externalPID(Int32)

    public var pid: Int32 {
        switch self {
        case .selfProcess: return getpid()
        case .externalPID(let p): return p
        }
    }

    public var isSelf: Bool {
        if case .selfProcess = self { return true }
        return false
    }

    public var metricPrefix: String {
        isSelf ? "self" : "target_process"
    }
}

public struct TargetProcessIdentity: Codable, Sendable, Equatable {
    public let pid: Int32
    public let isSelf: Bool
    public let metricNamespace: String
    public let executableName: String?
    public let startTimeSec: UInt64?
    public let startTimeUsec: UInt64?

    enum CodingKeys: String, CodingKey {
        case pid
        case isSelf = "is_self"
        case metricNamespace = "metric_namespace"
        case executableName = "executable_name"
        case startTimeSec = "start_time_sec"
        case startTimeUsec = "start_time_usec"
    }
}

public struct ProviderStatus: Codable, Sendable, Equatable {
    public let provider: String
    public let status: String
    public let detail: String?

    public init(provider: String, status: String, detail: String? = nil) {
        self.provider = provider
        self.status = status
        self.detail = detail
    }

    public static func evaluate(provider: String, samples: [MetricSample], explicitNote: String? = nil) -> ProviderStatus {
        guard !samples.isEmpty else {
            return ProviderStatus(provider: provider, status: "failed", detail: explicitNote ?? "no_samples_emitted")
        }
        let availableCount = samples.filter { $0.availability == .available || $0.availability == .experimental }.count
        let warmingCount = samples.filter { $0.availability == .insufficientSamples }.count
        let failed = samples.filter {
            $0.availability != .available && $0.availability != .experimental && $0.availability != .insufficientSamples
        }

        if failed.isEmpty && warmingCount == 0 {
            return ProviderStatus(provider: provider, status: "ok", detail: explicitNote)
        }
        if failed.isEmpty && availableCount == 0 && warmingCount > 0 {
            return ProviderStatus(provider: provider, status: "warming_up", detail: "baseline_sample_required")
        }
        if failed.isEmpty && availableCount > 0 && warmingCount > 0 {
            return ProviderStatus(provider: provider, status: "warming_up", detail: "partial_baseline_required")
        }
        let reasons = failed.map { "\($0.metric):\($0.availability.rawValue)" }.joined(separator: ";")
        if availableCount == 0 && warmingCount == 0 {
            return ProviderStatus(provider: provider, status: "failed", detail: reasons)
        }
        return ProviderStatus(provider: provider, status: "partial", detail: reasons)
    }
}

public struct TelemetrySnapshot: Codable, Sendable, Equatable {
    public let schemaVersion: String
    public let sessionId: String
    public let sampleIndex: Int
    public let wallTimeUTC: String
    public let monotonicTimestampNs: UInt64
    public let elapsedIntervalSeconds: Double?
    public let samplingDurationMs: Double
    public let missedDeadline: Bool
    public let targetProcess: TargetProcessIdentity
    public let metrics: [MetricSample]
    public let providerStatuses: [ProviderStatus]

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case sessionId = "session_id"
        case sampleIndex = "sample_index"
        case wallTimeUTC = "wall_time_utc"
        case monotonicTimestampNs = "monotonic_timestamp_ns"
        case elapsedIntervalSeconds = "elapsed_interval_s"
        case samplingDurationMs = "sampling_duration_ms"
        case missedDeadline = "missed_deadline"
        case targetProcess = "target_process"
        case metrics
        case providerStatuses = "provider_statuses"
    }
}

public protocol OptionalTelemetryProvider: Sendable {
    var providerName: String { get }
    func sample(timestampNs: UInt64) async -> (metrics: [MetricSample], status: ProviderStatus)
}

public actor SamplingCoordinator {
    public static let minIntervalMs = 250
    public static let maxIntervalMs = 60_000

    private let intervalMs: Int
    private let cpuTracker: CPUTelemetryTracker
    private let memoryProvider: MemoryTelemetryProvider
    private let thermalProvider: ThermalTelemetryProvider
    private let processTracker: ProcessTelemetryTracker
    private let processTarget: ProcessSamplingTarget
    private let optionalProviders: [OptionalTelemetryProvider]

    private var lastSampleTimestampNs: UInt64?

    public init(
        intervalMs: Int = 1000,
        target: ProcessSamplingTarget = .selfProcess,
        logicalCPUs: Int32 = Int32(ProcessInfo.processInfo.processorCount),
        cpuSource: CPUTickSource = MachCPUTickSource(),
        memorySource: MemoryTelemetrySource = MachMemoryTelemetrySource(),
        thermalSource: ThermalStateSource = ProcessInfoThermalSource(),
        processSource: ProcessMetricsSource = LibprocProcessSource(),
        optionalProviders: [OptionalTelemetryProvider] = []
    ) throws {
        guard intervalMs >= Self.minIntervalMs && intervalMs <= Self.maxIntervalMs else {
            throw OverdriveError.invalidArgument("Interval must be between \(Self.minIntervalMs)ms and \(Self.maxIntervalMs)ms")
        }
        self.intervalMs = intervalMs
        self.processTarget = target
        self.cpuTracker = CPUTelemetryTracker(source: cpuSource)
        self.memoryProvider = MemoryTelemetryProvider(source: memorySource)
        self.thermalProvider = ThermalTelemetryProvider(source: thermalSource)
        self.processTracker = ProcessTelemetryTracker(source: processSource, logicalCPUs: logicalCPUs)
        self.optionalProviders = optionalProviders
    }

    private func resolveTargetIdentity() -> TargetProcessIdentity {
        let pid = processTarget.pid
        var pathBuf = [UInt8](repeating: 0, count: Int(MAXPATHLEN))
        let pathOK = pathBuf.withUnsafeMutableBufferPointer { ptr in
            ptr.baseAddress!.withMemoryRebound(to: CChar.self, capacity: ptr.count) { cPtr in
                od_read_process_path(pid, cPtr, ptr.count) == 0
            }
        }
        let exeName: String? = pathOK ? {
            let len = pathBuf.firstIndex(of: 0) ?? pathBuf.count
            let full = String(decoding: pathBuf[..<len], as: UTF8.self)
            return URL(fileURLWithPath: full).lastPathComponent
        }() : nil

        var ppid: Int32 = 0
        var startSec: UInt64 = 0
        var startUsec: UInt64 = 0
        var err: Int32 = 0
        let bsdOK = od_read_process_bsdinfo(pid, &ppid, &startSec, &startUsec, &err) == 0

        return TargetProcessIdentity(
            pid: pid,
            isSelf: processTarget.isSelf,
            metricNamespace: processTarget.metricPrefix,
            executableName: exeName,
            startTimeSec: bsdOK ? startSec : nil,
            startTimeUsec: bsdOK ? startUsec : nil
        )
    }

    public func collectOnce(sessionId: String, sampleIndex: Int, missedDeadline: Bool = false) async -> TelemetrySnapshot {
        let startNs = OverdriveClock.monotonicNanoseconds()
        let elapsedS: Double? = lastSampleTimestampNs.flatMap { prev in
            startNs > prev ? Double(startNs - prev) / 1_000_000_000.0 : nil
        }
        lastSampleTimestampNs = startNs

        var metrics: [MetricSample] = []
        var statuses: [ProviderStatus] = []

        let cpuMetrics = cpuTracker.sample(timestampNs: startNs)
        metrics.append(contentsOf: cpuMetrics)
        statuses.append(ProviderStatus.evaluate(provider: "cpu", samples: cpuMetrics))

        let memMetrics = memoryProvider.sample(timestampNs: startNs)
        metrics.append(contentsOf: memMetrics)
        statuses.append(ProviderStatus.evaluate(provider: "memory", samples: memMetrics))

        let thermMetrics = thermalProvider.sample(timestampNs: startNs)
        metrics.append(contentsOf: thermMetrics)
        statuses.append(ProviderStatus.evaluate(provider: "thermal", samples: thermMetrics))

        let procMetrics = processTracker.sample(
            pid: processTarget.pid,
            timestampNs: startNs,
            metricPrefix: processTarget.metricPrefix
        )
        metrics.append(contentsOf: procMetrics)
        statuses.append(ProviderStatus.evaluate(provider: "process", samples: procMetrics))

        for opt in optionalProviders {
            let res = await opt.sample(timestampNs: startNs)
            metrics.append(contentsOf: res.metrics)
            statuses.append(res.status)
        }

        let targetIdent = resolveTargetIdentity()
        let endNs = OverdriveClock.monotonicNanoseconds()
        let durMs = Double(endNs >= startNs ? endNs - startNs : 0) / 1_000_000.0

        return TelemetrySnapshot(
            schemaVersion: OverdriveVersion.telemetrySchemaVersion,
            sessionId: sessionId,
            sampleIndex: sampleIndex,
            wallTimeUTC: OverdriveClock.wallClockISO8601(),
            monotonicTimestampNs: startNs,
            elapsedIntervalSeconds: elapsedS,
            samplingDurationMs: durMs,
            missedDeadline: missedDeadline,
            targetProcess: targetIdent,
            metrics: metrics,
            providerStatuses: statuses
        )
    }

    public func run(
        maxSamples: Int?,
        maxDurationSeconds: Double?,
        onSnapshot: @Sendable (TelemetrySnapshot) async throws -> Void
    ) async throws {
        let sessionId = UUID().uuidString
        let intervalNs = UInt64(intervalMs) * 1_000_000
        let runStartNs = OverdriveClock.monotonicNanoseconds()
        var nextDeadlineNs = runStartNs
        var idx = 0
        var missedNext = false

        while !Task.isCancelled {
            if let maxS = maxSamples, idx >= maxS { break }
            if let maxD = maxDurationSeconds {
                let elapsed = Double(OverdriveClock.monotonicNanoseconds() - runStartNs) / 1_000_000_000.0
                if idx > 0 && elapsed >= maxD { break }
            }

            let snap = await collectOnce(sessionId: sessionId, sampleIndex: idx, missedDeadline: missedNext)
            try await onSnapshot(snap)
            idx += 1

            if let maxS = maxSamples, idx >= maxS { break }

            nextDeadlineNs = nextDeadlineNs &+ intervalNs
            let nowNs = OverdriveClock.monotonicNanoseconds()
            if nowNs >= nextDeadlineNs {
                missedNext = true
                nextDeadlineNs = nowNs
            } else {
                missedNext = false
                let sleepNs = nextDeadlineNs - nowNs
                try await Task.sleep(nanoseconds: sleepNs)
            }
        }
    }
}
