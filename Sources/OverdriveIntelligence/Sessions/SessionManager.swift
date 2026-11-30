import Foundation
import OverdriveCore
import OverdriveGames
import OverdrivePersistence
import OverdrivePower
import OverdriveTelemetry

public enum SessionLifecycleState: String, Codable, Sendable, Equatable {
    case idle = "idle"
    case gameDetected = "game_detected"
    case preparingSession = "preparing_session"
    case sessionActive = "session_active"
    case sessionEnding = "session_ending"
    case sessionComplete = "session_complete"
    case interrupted = "interrupted"
    case recoveryRequired = "recovery_required"
}

public struct SessionSnapshot: Codable, Sendable, Equatable {
    public let state: SessionLifecycleState
    public let sessionId: String?
    public let selectedGame: UniversalGameIdentity?
    public let startedAtUTC: String?
    public let elapsedSeconds: Double
    public let sampleCount: Int
    public let missedDeadlines: Int
    public let latestTelemetry: TelemetrySnapshot?
    public let latestReadiness: SessionReadinessAssessment?
    public let recentTelemetryHistory: [TelemetrySnapshot]
    public let warnings: [String]
    public let experimentalPowerEnabled: Bool
    public let monitoringStatus: String
    public let terminationReason: String?

    public static let initialIdle = SessionSnapshot(
        state: .idle,
        sessionId: nil,
        selectedGame: nil,
        startedAtUTC: nil,
        elapsedSeconds: 0,
        sampleCount: 0,
        missedDeadlines: 0,
        latestTelemetry: nil,
        latestReadiness: nil,
        recentTelemetryHistory: [],
        warnings: [],
        experimentalPowerEnabled: false,
        monitoringStatus: "idle",
        terminationReason: nil
    )
}

/// Automatic & manual gaming session lifecycle manager backed by native Swift telemetry and SQLite persistence.
/// Reuses SamplingCoordinator (1 Hz default, bounded ring buffer, experimental power opt-in disabled by default).
public actor SessionManager {
    private let discoveryService: UniversalGameDiscoveryService
    private let readinessEngine: SessionReadinessEngine
    private let repository: OverdriveRepository
    private let maxHistorySamples: Int
    private let persistSamples: Bool
    private let intervalMs: Int
    private let cpuSourceFactory: @Sendable () -> CPUTickSource
    private let memorySourceFactory: @Sendable () -> MemoryTelemetrySource
    private let thermalSourceFactory: @Sendable () -> ThermalStateSource
    private let processSourceFactory: @Sendable () -> ProcessMetricsSource
    private let optionalPowerProviderFactory: @Sendable () -> OptionalTelemetryProvider?

    private var currentState: SessionLifecycleState = .idle
    private var currentSessionId: String?
    private var activeGame: UniversalGameIdentity?
    private var activeProcessIdentity: UniversalProcessIdentity?
    private var startUTC: String?
    private var startMonotonicNs: UInt64 = 0
    private var samplingCoordinator: SamplingCoordinator?
    private var sampleIndexCounter: Int = 0
    private var missedDeadlinesCount: Int = 0
    private var historyBuffer: [TelemetrySnapshot] = []
    private var latestReadiness: SessionReadinessAssessment?
    private var warnings: [String] = []
    private var experimentalPowerEnabled: Bool = false
    private var monitoringStatus: String = "idle"
    private var terminationReason: String?
    private var pendingSleepWake: Bool = false
    private var monitoringTask: Task<Void, Never>?
    private var continuations: [UUID: AsyncStream<SessionSnapshot>.Continuation] = [:]

    public init(
        discoveryService: UniversalGameDiscoveryService,
        readinessEngine: SessionReadinessEngine,
        repository: OverdriveRepository,
        intervalMs: Int = 1000,
        maxHistorySamples: Int = 3600,
        persistSamples: Bool = true,
        cpuSourceFactory: @escaping @Sendable () -> CPUTickSource = { MachCPUTickSource() },
        memorySourceFactory: @escaping @Sendable () -> MemoryTelemetrySource = { MachMemoryTelemetrySource() },
        thermalSourceFactory: @escaping @Sendable () -> ThermalStateSource = { ProcessInfoThermalSource() },
        processSourceFactory: @escaping @Sendable () -> ProcessMetricsSource = { LibprocProcessSource() },
        optionalPowerProviderFactory: @escaping @Sendable () -> OptionalTelemetryProvider? = { nil }
    ) {
        self.discoveryService = discoveryService
        self.readinessEngine = readinessEngine
        self.repository = repository
        self.intervalMs = intervalMs
        self.maxHistorySamples = max(10, maxHistorySamples)
        self.persistSamples = persistSamples
        self.cpuSourceFactory = cpuSourceFactory
        self.memorySourceFactory = memorySourceFactory
        self.thermalSourceFactory = thermalSourceFactory
        self.processSourceFactory = processSourceFactory
        self.optionalPowerProviderFactory = optionalPowerProviderFactory
    }

    public func currentSnapshot() -> SessionSnapshot {
        let elapsed = startMonotonicNs > 0
            ? Double(OverdriveClock.monotonicNanoseconds() &- startMonotonicNs) / 1e9
            : 0
        return SessionSnapshot(
            state: currentState,
            sessionId: currentSessionId,
            selectedGame: activeGame,
            startedAtUTC: startUTC,
            elapsedSeconds: elapsed,
            sampleCount: sampleIndexCounter,
            missedDeadlines: missedDeadlinesCount,
            latestTelemetry: historyBuffer.last,
            latestReadiness: latestReadiness,
            recentTelemetryHistory: historyBuffer,
            warnings: warnings,
            experimentalPowerEnabled: experimentalPowerEnabled,
            monitoringStatus: monitoringStatus,
            terminationReason: terminationReason
        )
    }

    public func snapshotStream() -> AsyncStream<SessionSnapshot> {
        let id = UUID()
        return AsyncStream { continuation in
            continuations[id] = continuation
            continuation.yield(currentSnapshot())
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeContinuation(id) }
            }
        }
    }

    /// Reconcile interrupted/active sessions persisted before an unexpected OVERDRIVE termination.
    public func checkAndRecoverInterruptedSessions() async throws -> [PersistedGamingSession] {
        let recent = try await repository.listSessions(limit: 20)
        var recovered: [PersistedGamingSession] = []
        for var s in recent where s.completionState == .active {
            s.completionState = .crashedOrRecovered
            s.endTimeUTC = OverdriveClock.wallClockISO8601()
            s.warnings.append("session_recovered_after_unexpected_exit")
            try await repository.saveSession(s)
            recovered.append(s)
        }
        if !recovered.isEmpty && currentState == .idle {
            currentState = .recoveryRequired
            warnings.append("Recovered \(recovered.count) interrupted session(s) from prior run.")
            emitSnapshot()
        }
        return recovered
    }

    /// Automatic detection step: selects unambiguously running game or surfaces multiple-game / wrapper ambiguity cleanly.
    public func scanForRunningGames() -> UniversalDiscoverySnapshot {
        let snap = discoveryService.discoverAll()
        let running = snap.games.filter { $0.runningStatus == .running }
        if currentState == .idle || currentState == .gameDetected || currentState == .sessionComplete || currentState == .interrupted {
            if running.count == 1, let candidate = running.first {
                activeGame = candidate
                currentState = .gameDetected
                terminationReason = nil
                emitSnapshot()
            } else if running.count > 1 {
                warnings.append("multiple_simultaneous_games_running(\(running.count)): manual selection recommended.")
                currentState = .gameDetected
                emitSnapshot()
            }
        }
        return snap
    }

    public func startSession(
        for game: UniversalGameIdentity,
        experimentalPower: Bool = false,
        configFingerprint: String? = nil,
        startBackgroundLoop: Bool = false
    ) async throws -> SessionSnapshot {
        if currentState == .sessionActive {
            try await endSession(reason: "replaced_by_new_session", completionState: .interrupted)
        }

        currentState = .preparingSession
        activeGame = game
        activeProcessIdentity = game.processIdentity
        experimentalPowerEnabled = experimentalPower
        historyBuffer = []
        sampleIndexCounter = 0
        missedDeadlinesCount = 0
        warnings = []
        terminationReason = nil
        monitoringStatus = "initializing"
        emitSnapshot()

        let target: ProcessSamplingTarget = {
            if let pid = game.processIdentity?.pid {
                return .externalPID(pid)
            }
            warnings.append("no_verified_target_pid: system_telemetry_only")
            return .selfProcess
        }()

        var optionalProviders: [OptionalTelemetryProvider] = []
        if experimentalPower, let p = optionalPowerProviderFactory() {
            optionalProviders.append(p)
        }

        let coordinator = try SamplingCoordinator(
            intervalMs: intervalMs,
            target: target,
            cpuSource: cpuSourceFactory(),
            memorySource: memorySourceFactory(),
            thermalSource: thermalSourceFactory(),
            processSource: processSourceFactory(),
            optionalProviders: optionalProviders
        )

        self.samplingCoordinator = coordinator
        let sid = "sess_\(UUID().uuidString.lowercased())"
        self.currentSessionId = sid
        self.startUTC = OverdriveClock.wallClockISO8601()
        self.startMonotonicNs = OverdriveClock.monotonicNanoseconds()
        self.currentState = .sessionActive
        self.monitoringStatus = "active_\(intervalMs)ms"

        let initialRecord = makePersistedSession(completion: .active, configFingerprint: configFingerprint)
        try await repository.saveSession(initialRecord)
        emitSnapshot()

        if startBackgroundLoop {
            launchBackgroundLoop()
        }
        return currentSnapshot()
    }

    public func collectSingleSample(configFingerprint: String? = nil) async throws -> SessionSnapshot {
        guard currentState == .sessionActive, let coordinator = samplingCoordinator else {
            return currentSnapshot()
        }

        // Check process continuity / termination / PID reuse
        if let expected = activeProcessIdentity, let g = activeGame {
            let latestSnap = discoveryService.discoverAll()
            let updatedGame = latestSnap.games.first(where: { $0.gameId == g.gameId })
            if let ug = updatedGame {
                if ug.runningStatus == .notRunning || ug.runningStatus == .installedNotRunning {
                    try await endSession(reason: "target_game_exited", completionState: .complete, configFingerprint: configFingerprint)
                    return currentSnapshot()
                }
                if let newPid = ug.processIdentity, !expected.matchesProcess(newPid) {
                    warnings.append("target_process_identity_changed_or_pid_reused(old=\(expected.pid), new=\(newPid.pid))")
                    try await endSession(reason: "process_relaunch_or_pid_reuse", completionState: .interrupted, configFingerprint: configFingerprint)
                    return currentSnapshot()
                }
            }
        }

        let sample = await coordinator.collectOnce(sessionId: currentSessionId ?? "unknown", sampleIndex: sampleIndexCounter)
        sampleIndexCounter += 1
        if sample.missedDeadline && !pendingSleepWake {
            missedDeadlinesCount += 1
        }
        pendingSleepWake = false

        historyBuffer.append(sample)
        if historyBuffer.count > maxHistorySamples {
            historyBuffer.removeFirst(historyBuffer.count - maxHistorySamples)
        }

        let readiness = await readinessEngine.assess(
            telemetry: sample,
            selectedGame: activeGame,
            experimentalPowerEnabled: experimentalPowerEnabled
        )
        self.latestReadiness = readiness
        if readiness.overallSeverity == .urgent || readiness.overallSeverity == .warning {
            let warnTag = "\(readiness.overallSeverity.rawValue):\(readiness.overallHeadline)"
            if !warnings.contains(warnTag) {
                warnings.append(warnTag)
            }
        }

        if persistSamples, let sid = currentSessionId {
            let pt = mapTelemetryPoint(sample: sample, readiness: readiness, sessionId: sid)
            try await repository.appendTelemetryPoints([pt], maxPointsPerSession: maxHistorySamples)
        }

        let updatedRecord = makePersistedSession(completion: .active, configFingerprint: configFingerprint)
        try await repository.saveSession(updatedRecord)
        emitSnapshot()
        return currentSnapshot()
    }

    public func handleSystemSleep() {
        guard currentState == .sessionActive else { return }
        pendingSleepWake = true
        warnings.append("system_sleep_detected_at_\(OverdriveClock.wallClockISO8601())")
        monitoringStatus = "paused_for_sleep"
        emitSnapshot()
    }

    public func handleSystemWake() {
        guard currentState == .sessionActive else { return }
        pendingSleepWake = true
        warnings.append("system_wake_detected_at_\(OverdriveClock.wallClockISO8601())")
        monitoringStatus = "active_\(intervalMs)ms"
        emitSnapshot()
    }

    public func handleCollectorFailure(_ reason: String) async throws {
        warnings.append("collector_failure:\(reason)")
        try await endSession(reason: "collector_failure:\(reason)", completionState: .interrupted)
    }

    public func endSession(
        reason: String = "user_stopped",
        completionState: SessionCompletionState = .complete,
        configFingerprint: String? = nil
    ) async throws {
        monitoringTask?.cancel()
        monitoringTask = nil

        guard currentState == .sessionActive || currentState == .preparingSession else {
            return
        }
        currentState = .sessionEnding
        terminationReason = reason
        monitoringStatus = "stopped"
        emitSnapshot()

        let finalRecord = makePersistedSession(completion: completionState, endTime: OverdriveClock.wallClockISO8601(), configFingerprint: configFingerprint)
        try await repository.saveSession(finalRecord)

        samplingCoordinator = nil
        currentState = (completionState == .complete) ? .sessionComplete : .interrupted
        emitSnapshot()
    }

    private func launchBackgroundLoop() {
        monitoringTask?.cancel()
        let sleepNs = UInt64(intervalMs) * 1_000_000
        monitoringTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                do {
                    _ = try await self.collectSingleSample()
                } catch {
                    try? await self.handleCollectorFailure(error.localizedDescription)
                    break
                }
                let active = await self.isActive()
                if !active { break }
                try? await Task.sleep(nanoseconds: sleepNs)
            }
        }
    }

    private func isActive() -> Bool {
        currentState == .sessionActive
    }

    private func removeContinuation(_ id: UUID) {
        continuations.removeValue(forKey: id)
    }

    private func emitSnapshot() {
        let snap = currentSnapshot()
        for cont in continuations.values {
            cont.yield(snap)
        }
    }

    private func makePersistedSession(
        completion: SessionCompletionState,
        endTime: String? = nil,
        configFingerprint: String? = nil
    ) -> PersistedGamingSession {
        let host = CapabilityRegistry.detectHostProfile()
        let elapsed = startMonotonicNs > 0
            ? Double(OverdriveClock.monotonicNanoseconds() &- startMonotonicNs) / 1e9
            : 0
        let sysCPUs = historyBuffer.compactMap { metricDouble($0, key: "cpu.utilization.system") }
        let tgtCPUs = historyBuffer.compactMap { metricDouble($0, key: "target_process.cpu.utilization_total") }
        let footprints = historyBuffer.compactMap { metricDouble($0, key: "target_process.memory.phys_footprint").map { UInt64(max(0, $0)) } }
        let memStates = Array(Set(historyBuffer.compactMap { metricString($0, key: "memory.pressure.level") })).sorted()
        let thermStates = Array(Set(historyBuffer.compactMap { metricString($0, key: "thermal.state") })).sorted()
        let maxTherm = thermStates.max(by: { thermalRank($0) < thermalRank($1) })
        let cpuPowers = historyBuffer.compactMap { metricDouble($0, key: "power.cpu.experimental") }
        let gpuPowers = historyBuffer.compactMap { metricDouble($0, key: "power.gpu.experimental") }

        return PersistedGamingSession(
            sessionId: currentSessionId ?? "unknown",
            gameId: activeGame?.gameId ?? "unknown",
            gameName: activeGame?.displayName ?? "Unknown Game",
            runtimeClassification: activeGame?.runtimeClassification.rawValue ?? GameRuntimeClassification.customUnknown.rawValue,
            launcherClassification: activeGame?.launcherClassification.rawValue ?? GameLauncherClassification.unknown.rawValue,
            adapterId: activeGame?.adapterId,
            startTimeUTC: startUTC ?? OverdriveClock.wallClockISO8601(),
            endTimeUTC: endTime,
            durationSeconds: elapsed,
            hostModel: host.modelIdentifier,
            osVersion: host.osVersionString,
            osBuild: host.osBuild,
            sampleCount: sampleIndexCounter,
            missedDeadlines: missedDeadlinesCount,
            cpuSystemMedianPct: median(sysCPUs),
            targetProcessCPUMedianPct: median(tgtCPUs),
            targetProcessPhysFootprintMaxBytes: footprints.max(),
            memoryPressureStates: memStates,
            thermalStatesObserved: thermStates,
            thermalMaxState: maxTherm,
            powerExperimentalEnabled: experimentalPowerEnabled,
            cpuMeanPowerW: mean(cpuPowers),
            gpuMeanPowerW: mean(gpuPowers),
            monitoringStatus: monitoringStatus,
            warnings: warnings,
            configurationFingerprint: configFingerprint,
            verifiedBenchmarkRenderedFPS: nil,
            verifiedBenchmarkPresentationFPS: nil,
            completionState: completion
        )
    }

    private func mapTelemetryPoint(
        sample: TelemetrySnapshot,
        readiness: SessionReadinessAssessment,
        sessionId: String
    ) -> PersistedTelemetryPoint {
        PersistedTelemetryPoint(
            sessionId: sessionId,
            sampleIndex: sample.sampleIndex,
            wallTimeUTC: sample.wallTimeUTC,
            monotonicTimestampNs: sample.monotonicTimestampNs,
            systemCPUPct: metricDouble(sample, key: "cpu.utilization.system"),
            targetCPUPct: metricDouble(sample, key: "target_process.cpu.utilization_total"),
            targetPhysFootprintBytes: metricDouble(sample, key: "target_process.memory.phys_footprint").map { UInt64(max(0, $0)) },
            swapUsedBytes: metricDouble(sample, key: "memory.swap.used").map { UInt64(max(0, $0)) },
            memoryPressure: metricString(sample, key: "memory.pressure.level"),
            thermalState: metricString(sample, key: "thermal.state"),
            lowPowerMode: metricBool(sample, key: "power.low_power_mode"),
            acAttached: readiness.powerSource.valid ? readiness.powerSource.acAttached : nil,
            cpuPowerW: metricDouble(sample, key: "power.cpu.experimental"),
            gpuPowerW: metricDouble(sample, key: "power.gpu.experimental")
        )
    }

    private func thermalRank(_ state: String) -> Int {
        switch state {
        case "nominal": return 0
        case "fair": return 1
        case "serious": return 2
        case "critical": return 3
        default: return -1
        }
    }

    private func median(_ vals: [Double]) -> Double? {
        guard !vals.isEmpty else { return nil }
        let s = vals.sorted()
        let mid = s.count / 2
        return s.count % 2 == 0 ? 0.5 * (s[mid - 1] + s[mid]) : s[mid]
    }

    private func mean(_ vals: [Double]) -> Double? {
        guard !vals.isEmpty else { return nil }
        return vals.reduce(0, +) / Double(vals.count)
    }

    private func metricString(_ snap: TelemetrySnapshot, key: String) -> String? {
        guard let m = snap.metrics.first(where: { $0.metric == key }),
              case .string(let s) = m.value else { return nil }
        return s
    }

    private func metricBool(_ snap: TelemetrySnapshot, key: String) -> Bool? {
        guard let m = snap.metrics.first(where: { $0.metric == key }),
              case .boolean(let b) = m.value else { return nil }
        return b
    }

    private func metricDouble(_ snap: TelemetrySnapshot, key: String) -> Double? {
        guard let m = snap.metrics.first(where: { $0.metric == key }) else { return nil }
        switch m.value {
        case .double(let n): return n
        case .integer(let i): return Double(i)
        default: return nil
        }
    }
}
