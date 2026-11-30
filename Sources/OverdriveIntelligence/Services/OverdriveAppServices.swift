import CommonCrypto
import Foundation
import OverdriveBenchmark
import OverdriveCore
import OverdriveGames
import OverdrivePersistence
import OverdrivePower
import OverdriveTelemetry

public protocol CapabilityServicing: Sendable {
    func hostProfile() -> HostHardwareProfile
    func evaluateCapabilities(experimentalPowerEnabled: Bool) -> [CapabilityDescriptor]
}

public struct NativeCapabilityService: CapabilityServicing {
    public init() {}

    public func hostProfile() -> HostHardwareProfile {
        CapabilityRegistry.detectHostProfile()
    }

    public func evaluateCapabilities(experimentalPowerEnabled: Bool = false) -> [CapabilityDescriptor] {
        CapabilityRegistry.evaluateCapabilities(experimentalPowerEnabled: experimentalPowerEnabled)
    }
}

public actor NativeGameLibraryService {
    private let discovery: UniversalGameDiscoveryService
    private let repository: OverdriveRepository

    public init(discovery: UniversalGameDiscoveryService, repository: OverdriveRepository) {
        self.discovery = discovery
        self.repository = repository
    }

    public func loadCustomEntriesFromPersistence() async throws -> [CustomGameRegistration] {
        let entries = try await repository.listGames(customOnly: true)
        var out: [CustomGameRegistration] = []
        for e in entries {
            let rt = GameRuntimeClassification(rawValue: e.runtimeClassification) ?? .customUnknown
            let lt = GameLauncherClassification(rawValue: e.launcherClassification) ?? .manualSelection
            let reg = CustomGameRegistration(
                gameId: e.gameId,
                displayName: e.displayName,
                bundleIdentifier: e.bundleIdentifier,
                applicationPath: e.applicationPath,
                executablePath: e.executablePath,
                executableName: e.executablePath.map { URL(fileURLWithPath: $0).lastPathComponent },
                runtimeClassification: rt,
                launcherClassification: lt,
                createdAtUTC: e.createdAtUTC,
                updatedAtUTC: e.updatedAtUTC
            )
            discovery.registerCustomEntry(reg)
            out.append(reg)
        }
        return out
    }

    public func refreshCatalog() async throws -> UniversalDiscoverySnapshot {
        _ = try await loadCustomEntriesFromPersistence()
        let snap = discovery.discoverAll()
        let now = OverdriveClock.wallClockISO8601()
        for g in snap.games where !g.gameId.hasPrefix("runtime.") {
            try await repository.upsertGame(PersistedGameEntry(
                gameId: g.gameId,
                displayName: g.displayName,
                bundleIdentifier: g.bundleIdentifier,
                applicationPath: g.applicationPath,
                executablePath: g.executablePath,
                runtimeClassification: g.runtimeClassification.rawValue,
                launcherClassification: g.launcherClassification.rawValue,
                isCustomRegistered: g.isCustomRegistered,
                adapterId: g.adapterId,
                notes: g.attributionNote,
                createdAtUTC: now,
                updatedAtUTC: now
            ))
        }
        return snap
    }

    public func registerApplicationBundle(at appPath: String, customName: String? = nil) async throws -> CustomGameRegistration {
        let reg = try discovery.registerApplicationBundle(at: appPath, customName: customName)
        try await persistCustom(reg)
        return reg
    }

    public func registerRunningProcess(_ process: RunningProcessRecord, customName: String? = nil) async throws -> CustomGameRegistration {
        let reg = try discovery.registerRunningProcess(process, customName: customName)
        try await persistCustom(reg)
        return reg
    }

    public func renameCustomEntry(gameId: String, newName: String) async throws -> CustomGameRegistration {
        let reg = try discovery.renameCustomEntry(gameId: gameId, newName: newName)
        try await persistCustom(reg)
        return reg
    }

    public func forgetCustomEntry(gameId: String) async throws -> Bool {
        let removed = discovery.forgetCustomEntry(gameId: gameId)
        try await repository.deleteGame(gameId: gameId)
        return removed
    }

    public func selectableRunningProcesses() -> [RunningProcessRecord] {
        discovery.listSelectableRunningProcesses()
    }

    private func persistCustom(_ reg: CustomGameRegistration) async throws {
        try await repository.upsertGame(PersistedGameEntry(
            gameId: reg.gameId,
            displayName: reg.displayName,
            bundleIdentifier: reg.bundleIdentifier,
            applicationPath: reg.applicationPath,
            executablePath: reg.executablePath,
            runtimeClassification: reg.runtimeClassification.rawValue,
            launcherClassification: reg.launcherClassification.rawValue,
            isCustomRegistered: true,
            adapterId: nil,
            notes: "User custom game registration",
            createdAtUTC: reg.createdAtUTC,
            updatedAtUTC: reg.updatedAtUTC
        ))
    }
}

public actor NativeBenchmarkService {
    private let adapters: GameAdapterRegistry
    private let repository: OverdriveRepository

    public init(adapters: GameAdapterRegistry, repository: OverdriveRepository) {
        self.adapters = adapters
        self.repository = repository
    }

    public func importBenchmark(directory: String, for game: UniversalGameIdentity, sessionId: String? = nil) async throws -> PersistedImportedBenchmark {
        let adapter = adapters.adapter(for: game)
        let parsed = try adapter.parseBenchmark(atDirectory: directory)
        let repJSON = try SafeJSON.encodeLine(parsed)
        let bid = "bm_\(UUID().uuidString.lowercased())"
        let record = PersistedImportedBenchmark(
            benchmarkId: bid,
            gameId: game.gameId,
            sessionId: sessionId,
            sourcePath: directory,
            importedAtUTC: OverdriveClock.wallClockISO8601(),
            completenessStatus: parsed.completenessStatus.rawValue,
            frameGenerationStatus: parsed.frameStats.frameGenerationStatus.rawValue,
            renderedAvgFPS: parsed.frameStats.renderedAverageFPS,
            presentationAvgFPS: parsed.frameStats.presentationAverageFPS,
            onePctLowFPS: parsed.frameStats.onePctLowFPSSlowest1PctMean,
            p99FrameTimeMs: parsed.frameStats.p99FrameTimeMs,
            totalDurationSeconds: parsed.frameStats.totalDurationSeconds,
            configFingerprint: nil,
            reportJSON: repJSON
        )
        try await repository.saveBenchmark(record)
        return record
    }

    public func compareImportedBenchmarks(baselineId: String, candidateId: String) async throws -> PersistedBenchmarkComparison {
        let all = try await repository.listBenchmarks(limit: 500)
        guard let bRec = all.first(where: { $0.benchmarkId == baselineId }),
              let cRec = all.first(where: { $0.benchmarkId == candidateId }),
              let bData = bRec.reportJSON.data(using: .utf8),
              let cData = cRec.reportJSON.data(using: .utf8) else {
            throw OverdriveError.invalidArgument("Baseline or candidate benchmark not found in persistence")
        }
        let dec = JSONDecoder()
        let bReport = try dec.decode(BenchmarkAnalysisReport.self, from: bData)
        let cReport = try dec.decode(BenchmarkAnalysisReport.self, from: cData)
        let cmp = try BenchmarkComparator.compare(baseline: bReport, candidate: cReport)
        let cmpJSON = try SafeJSON.encodeLine(cmp)
        let cid = "cmp_\(UUID().uuidString.lowercased())"
        let renderedDeltaPct = cmp.deltas.first(where: { $0.metric == "avg_fps" })?.relativeDeltaPercent
        let onePctDeltaPct = cmp.deltas.first(where: { $0.metric == "one_pct_low_fps_slowest_1pct_mean" })?.relativeDeltaPercent
        let persisted = PersistedBenchmarkComparison(
            comparisonId: cid,
            baselineBenchmarkId: baselineId,
            candidateBenchmarkId: candidateId,
            comparedAtUTC: OverdriveClock.wallClockISO8601(),
            comparabilityStatus: cmp.comparability.rawValue,
            renderedFPSDeltaPct: renderedDeltaPct,
            onePctLowDeltaPct: onePctDeltaPct,
            noiseFloorPct: nil,
            reportJSON: cmpJSON
        )
        try await repository.saveBenchmarkComparison(persisted)
        return persisted
    }

    public func listBenchmarks(gameId: String? = nil) async throws -> [PersistedImportedBenchmark] {
        try await repository.listBenchmarks(gameId: gameId)
    }

    public func listComparisons() async throws -> [PersistedBenchmarkComparison] {
        try await repository.listBenchmarkComparisons()
    }
}

public actor NativeRecommendationService {
    private let repository: OverdriveRepository
    private let capabilityService: CapabilityServicing

    public init(repository: OverdriveRepository, capabilityService: CapabilityServicing = NativeCapabilityService()) {
        self.repository = repository
        self.capabilityService = capabilityService
    }

    public func availableProfiles(for game: UniversalGameIdentity?) -> [ConsumerProfileDescriptor] {
        ProfileCatalog.profiles(for: game)
    }

    public func generateRecommendations(
        for game: UniversalGameIdentity,
        readiness: SessionReadinessAssessment?,
        selectedProfile: ConsumerProfileKind = .balanced
    ) -> [OptimizationRecommendation] {
        ProfileAdvisor.recommend(
            for: game,
            readiness: readiness,
            host: capabilityService.hostProfile(),
            selectedProfile: selectedProfile
        )
    }

    public func recordDecision(_ rec: OptimizationRecommendation, decision: String) async throws {
        let entry = PersistedRecommendationRecord(
            recordId: "rh_\(UUID().uuidString.lowercased())",
            recommendationId: rec.recommendationId,
            gameId: rec.applicableGameId,
            createdAtUTC: OverdriveClock.wallClockISO8601(),
            confidence: rec.confidence.rawValue,
            userDecision: decision,
            summaryText: rec.proposedAction,
            payloadJSON: try SafeJSON.encodeLine(rec)
        )
        try await repository.recordRecommendation(entry)
    }
}

/// Top-level dependency container exposing clean native Swift service boundaries for Phase 6 SwiftUI without CLI/Python dependencies.
public final class OverdriveAppServices: @unchecked Sendable {
    public let repository: OverdriveRepository
    public let capabilityService: CapabilityServicing
    public let discoveryService: UniversalGameDiscoveryService
    public let gameLibraryService: NativeGameLibraryService
    public let readinessService: SessionReadinessEngine
    public let adapterRegistry: GameAdapterRegistry
    public let sessionManager: SessionManager
    public let benchmarkService: NativeBenchmarkService
    public let recommendationService: NativeRecommendationService
    public let configurationService: ConfigurationTransactionService

    public init(
        databasePath: String,
        backupsDirectory: URL,
        discoverySource: UniversalDiscoveryEnvironmentSource = MacOSUniversalDiscoverySource(),
        readinessReader: ReadinessEnvironmentReader = MacOSReadinessEnvironmentReader(),
        authorizedConfigRoots: [String] = [],
        telemetryIntervalMs: Int = 1000,
        persistTelemetrySamples: Bool = true
    ) throws {
        self.repository = try OverdriveRepository(databasePath: databasePath, backupsDirectoryURL: backupsDirectory)
        self.capabilityService = NativeCapabilityService()
        self.adapterRegistry = GameAdapterRegistry(adapters: [Cyberpunk2077Adapter()])
        self.discoveryService = UniversalGameDiscoveryService(
            source: discoverySource,
            verifiedAdapterIDs: adapterRegistry.verifiedAdapterIDs
        )
        self.gameLibraryService = NativeGameLibraryService(discovery: discoveryService, repository: repository)
        self.readinessService = SessionReadinessEngine(reader: readinessReader)
        self.sessionManager = SessionManager(
            discoveryService: discoveryService,
            readinessEngine: readinessService,
            repository: repository,
            intervalMs: telemetryIntervalMs,
            persistSamples: persistTelemetrySamples
        )
        self.benchmarkService = NativeBenchmarkService(adapters: adapterRegistry, repository: repository)
        self.recommendationService = NativeRecommendationService(repository: repository, capabilityService: capabilityService)
        self.configurationService = ConfigurationTransactionService(
            repository: repository,
            adapters: adapterRegistry,
            runningChecker: DiscoveryGameRunningChecker(discoveryService: discoveryService),
            backupsDirectory: backupsDirectory,
            authorizedPathRoots: authorizedConfigRoots
        )
    }

    public convenience init(applicationSupport: Bool = true) throws {
        let dbURL = try PersistenceLocation.defaultDatabaseURL()
        let backupsURL = try PersistenceLocation.defaultBackupsDirectory()
        // Note: authorizedConfigRoots defaults to empty (read-only safe) until explicitly authorized by user in Phase 6 UI.
        try self.init(databasePath: dbURL.path, backupsDirectory: backupsURL, authorizedConfigRoots: [])
    }
}
