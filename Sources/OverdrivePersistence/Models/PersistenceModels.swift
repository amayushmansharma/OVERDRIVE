import Foundation

public struct PersistedGameEntry: Codable, Sendable, Equatable {
    public let gameId: String
    public var displayName: String
    public var bundleIdentifier: String?
    public var applicationPath: String?
    public var executablePath: String?
    public var runtimeClassification: String
    public var launcherClassification: String
    public var isCustomRegistered: Bool
    public var adapterId: String?
    public var notes: String?
    public var createdAtUTC: String
    public var updatedAtUTC: String

    public init(
        gameId: String,
        displayName: String,
        bundleIdentifier: String? = nil,
        applicationPath: String? = nil,
        executablePath: String? = nil,
        runtimeClassification: String,
        launcherClassification: String,
        isCustomRegistered: Bool = false,
        adapterId: String? = nil,
        notes: String? = nil,
        createdAtUTC: String,
        updatedAtUTC: String
    ) {
        self.gameId = gameId
        self.displayName = displayName
        self.bundleIdentifier = bundleIdentifier
        self.applicationPath = applicationPath
        self.executablePath = executablePath
        self.runtimeClassification = runtimeClassification
        self.launcherClassification = launcherClassification
        self.isCustomRegistered = isCustomRegistered
        self.adapterId = adapterId
        self.notes = notes
        self.createdAtUTC = createdAtUTC
        self.updatedAtUTC = updatedAtUTC
    }
}

public enum SessionCompletionState: String, Codable, Sendable, Equatable {
    case active = "active"
    case complete = "complete"
    case interrupted = "interrupted"
    case crashedOrRecovered = "recovered"
    case failed = "failed"
}

public struct PersistedGamingSession: Codable, Sendable, Equatable {
    public let sessionId: String
    public let gameId: String
    public let gameName: String
    public let runtimeClassification: String
    public let launcherClassification: String
    public let adapterId: String?
    public let startTimeUTC: String
    public var endTimeUTC: String?
    public var durationSeconds: Double
    public let hostModel: String
    public let osVersion: String
    public let osBuild: String
    public var sampleCount: Int
    public var missedDeadlines: Int
    public var cpuSystemMedianPct: Double?
    public var targetProcessCPUMedianPct: Double?
    public var targetProcessPhysFootprintMaxBytes: UInt64?
    public var memoryPressureStates: [String]
    public var thermalStatesObserved: [String]
    public var thermalMaxState: String?
    public var powerExperimentalEnabled: Bool
    public var cpuMeanPowerW: Double?
    public var gpuMeanPowerW: Double?
    public var monitoringStatus: String
    public var warnings: [String]
    public var configurationFingerprint: String?
    /// Strictly nil unless a supported verified benchmark parser supplied genuine FPS data.
    public var verifiedBenchmarkRenderedFPS: Double?
    public var verifiedBenchmarkPresentationFPS: Double?
    public var completionState: SessionCompletionState

    public init(
        sessionId: String,
        gameId: String,
        gameName: String,
        runtimeClassification: String,
        launcherClassification: String,
        adapterId: String? = nil,
        startTimeUTC: String,
        endTimeUTC: String? = nil,
        durationSeconds: Double = 0,
        hostModel: String,
        osVersion: String,
        osBuild: String,
        sampleCount: Int = 0,
        missedDeadlines: Int = 0,
        cpuSystemMedianPct: Double? = nil,
        targetProcessCPUMedianPct: Double? = nil,
        targetProcessPhysFootprintMaxBytes: UInt64? = nil,
        memoryPressureStates: [String] = [],
        thermalStatesObserved: [String] = [],
        thermalMaxState: String? = nil,
        powerExperimentalEnabled: Bool = false,
        cpuMeanPowerW: Double? = nil,
        gpuMeanPowerW: Double? = nil,
        monitoringStatus: String = "idle",
        warnings: [String] = [],
        configurationFingerprint: String? = nil,
        verifiedBenchmarkRenderedFPS: Double? = nil,
        verifiedBenchmarkPresentationFPS: Double? = nil,
        completionState: SessionCompletionState = .active
    ) {
        self.sessionId = sessionId
        self.gameId = gameId
        self.gameName = gameName
        self.runtimeClassification = runtimeClassification
        self.launcherClassification = launcherClassification
        self.adapterId = adapterId
        self.startTimeUTC = startTimeUTC
        self.endTimeUTC = endTimeUTC
        self.durationSeconds = durationSeconds
        self.hostModel = hostModel
        self.osVersion = osVersion
        self.osBuild = osBuild
        self.sampleCount = sampleCount
        self.missedDeadlines = missedDeadlines
        self.cpuSystemMedianPct = cpuSystemMedianPct
        self.targetProcessCPUMedianPct = targetProcessCPUMedianPct
        self.targetProcessPhysFootprintMaxBytes = targetProcessPhysFootprintMaxBytes
        self.memoryPressureStates = memoryPressureStates
        self.thermalStatesObserved = thermalStatesObserved
        self.thermalMaxState = thermalMaxState
        self.powerExperimentalEnabled = powerExperimentalEnabled
        self.cpuMeanPowerW = cpuMeanPowerW
        self.gpuMeanPowerW = gpuMeanPowerW
        self.monitoringStatus = monitoringStatus
        self.warnings = warnings
        self.configurationFingerprint = configurationFingerprint
        self.verifiedBenchmarkRenderedFPS = verifiedBenchmarkRenderedFPS
        self.verifiedBenchmarkPresentationFPS = verifiedBenchmarkPresentationFPS
        self.completionState = completionState
    }
}

public struct PersistedTelemetryPoint: Codable, Sendable, Equatable {
    public let sessionId: String
    public let sampleIndex: Int
    public let wallTimeUTC: String
    public let monotonicTimestampNs: UInt64
    public let systemCPUPct: Double?
    public let targetCPUPct: Double?
    public let targetPhysFootprintBytes: UInt64?
    public let swapUsedBytes: UInt64?
    public let memoryPressure: String?
    public let thermalState: String?
    public let lowPowerMode: Bool?
    public let acAttached: Bool?
    public let cpuPowerW: Double?
    public let gpuPowerW: Double?

    public init(
        sessionId: String,
        sampleIndex: Int,
        wallTimeUTC: String,
        monotonicTimestampNs: UInt64,
        systemCPUPct: Double? = nil,
        targetCPUPct: Double? = nil,
        targetPhysFootprintBytes: UInt64? = nil,
        swapUsedBytes: UInt64? = nil,
        memoryPressure: String? = nil,
        thermalState: String? = nil,
        lowPowerMode: Bool? = nil,
        acAttached: Bool? = nil,
        cpuPowerW: Double? = nil,
        gpuPowerW: Double? = nil
    ) {
        self.sessionId = sessionId
        self.sampleIndex = sampleIndex
        self.wallTimeUTC = wallTimeUTC
        self.monotonicTimestampNs = monotonicTimestampNs
        self.systemCPUPct = systemCPUPct
        self.targetCPUPct = targetCPUPct
        self.targetPhysFootprintBytes = targetPhysFootprintBytes
        self.swapUsedBytes = swapUsedBytes
        self.memoryPressure = memoryPressure
        self.thermalState = thermalState
        self.lowPowerMode = lowPowerMode
        self.acAttached = acAttached
        self.cpuPowerW = cpuPowerW
        self.gpuPowerW = gpuPowerW
    }
}

public struct PersistedImportedBenchmark: Codable, Sendable, Equatable {
    public let benchmarkId: String
    public let gameId: String
    public let sessionId: String?
    public let sourcePath: String
    public let importedAtUTC: String
    public let completenessStatus: String
    public let frameGenerationStatus: String
    public let renderedAvgFPS: Double
    public let presentationAvgFPS: Double?
    public let onePctLowFPS: Double
    public let p99FrameTimeMs: Double
    public let totalDurationSeconds: Double
    public let configFingerprint: String?
    public let reportJSON: String

    public init(
        benchmarkId: String,
        gameId: String,
        sessionId: String? = nil,
        sourcePath: String,
        importedAtUTC: String,
        completenessStatus: String,
        frameGenerationStatus: String,
        renderedAvgFPS: Double,
        presentationAvgFPS: Double? = nil,
        onePctLowFPS: Double,
        p99FrameTimeMs: Double,
        totalDurationSeconds: Double,
        configFingerprint: String? = nil,
        reportJSON: String
    ) {
        self.benchmarkId = benchmarkId
        self.gameId = gameId
        self.sessionId = sessionId
        self.sourcePath = sourcePath
        self.importedAtUTC = importedAtUTC
        self.completenessStatus = completenessStatus
        self.frameGenerationStatus = frameGenerationStatus
        self.renderedAvgFPS = renderedAvgFPS
        self.presentationAvgFPS = presentationAvgFPS
        self.onePctLowFPS = onePctLowFPS
        self.p99FrameTimeMs = p99FrameTimeMs
        self.totalDurationSeconds = totalDurationSeconds
        self.configFingerprint = configFingerprint
        self.reportJSON = reportJSON
    }
}

public struct PersistedBenchmarkComparison: Codable, Sendable, Equatable {
    public let comparisonId: String
    public let baselineBenchmarkId: String
    public let candidateBenchmarkId: String
    public let comparedAtUTC: String
    public let comparabilityStatus: String
    public let renderedFPSDeltaPct: Double?
    public let onePctLowDeltaPct: Double?
    public let noiseFloorPct: Double?
    public let reportJSON: String

    public init(
        comparisonId: String,
        baselineBenchmarkId: String,
        candidateBenchmarkId: String,
        comparedAtUTC: String,
        comparabilityStatus: String,
        renderedFPSDeltaPct: Double? = nil,
        onePctLowDeltaPct: Double? = nil,
        noiseFloorPct: Double? = nil,
        reportJSON: String
    ) {
        self.comparisonId = comparisonId
        self.baselineBenchmarkId = baselineBenchmarkId
        self.candidateBenchmarkId = candidateBenchmarkId
        self.comparedAtUTC = comparedAtUTC
        self.comparabilityStatus = comparabilityStatus
        self.renderedFPSDeltaPct = renderedFPSDeltaPct
        self.onePctLowDeltaPct = onePctLowDeltaPct
        self.noiseFloorPct = noiseFloorPct
        self.reportJSON = reportJSON
    }
}

public struct PersistedUserPreferences: Codable, Sendable, Equatable {
    public var telemetryIntervalMs: Int
    public var experimentalPowerOptIn: Bool
    public var autoDetectRunningGames: Bool
    public var persistTelemetryHistory: Bool
    public var maxTelemetryPointsPerSession: Int
    public var selectedProfileId: String?

    public init(
        telemetryIntervalMs: Int = 1000,
        experimentalPowerOptIn: Bool = false,
        autoDetectRunningGames: Bool = true,
        persistTelemetryHistory: Bool = true,
        maxTelemetryPointsPerSession: Int = 3600,
        selectedProfileId: String? = "balanced"
    ) {
        self.telemetryIntervalMs = telemetryIntervalMs
        self.experimentalPowerOptIn = experimentalPowerOptIn
        self.autoDetectRunningGames = autoDetectRunningGames
        self.persistTelemetryHistory = persistTelemetryHistory
        self.maxTelemetryPointsPerSession = maxTelemetryPointsPerSession
        self.selectedProfileId = selectedProfileId
    }
}

public struct PersistedProfileDefinition: Codable, Sendable, Equatable {
    public let profileId: String
    public var name: String
    public var presetKind: String
    public var targetFPSCap: Int?
    public var settingsJSON: String
    public var isCustom: Bool
    public var updatedAtUTC: String

    public init(
        profileId: String,
        name: String,
        presetKind: String,
        targetFPSCap: Int? = nil,
        settingsJSON: String = "{}",
        isCustom: Bool = false,
        updatedAtUTC: String
    ) {
        self.profileId = profileId
        self.name = name
        self.presetKind = presetKind
        self.targetFPSCap = targetFPSCap
        self.settingsJSON = settingsJSON
        self.isCustom = isCustom
        self.updatedAtUTC = updatedAtUTC
    }
}

public struct PersistedRecommendationRecord: Codable, Sendable, Equatable {
    public let recordId: String
    public let recommendationId: String
    public let gameId: String
    public let createdAtUTC: String
    public let confidence: String
    public let userDecision: String
    public let summaryText: String
    public let payloadJSON: String

    public init(
        recordId: String,
        recommendationId: String,
        gameId: String,
        createdAtUTC: String,
        confidence: String,
        userDecision: String,
        summaryText: String,
        payloadJSON: String
    ) {
        self.recordId = recordId
        self.recommendationId = recommendationId
        self.gameId = gameId
        self.createdAtUTC = createdAtUTC
        self.confidence = confidence
        self.userDecision = userDecision
        self.summaryText = summaryText
        self.payloadJSON = payloadJSON
    }
}

public struct PersistedConfigurationBackup: Codable, Sendable, Equatable {
    public let backupId: String
    public let transactionId: String
    public let gameId: String
    public let configPath: String
    public let originalSHA256: String
    public let originalInode: UInt64
    public let originalPermissionsMode: Int32
    public let backupFilePath: String
    public let backupSHA256: String
    public let createdAtUTC: String

    public init(
        backupId: String,
        transactionId: String,
        gameId: String,
        configPath: String,
        originalSHA256: String,
        originalInode: UInt64,
        originalPermissionsMode: Int32,
        backupFilePath: String,
        backupSHA256: String,
        createdAtUTC: String
    ) {
        self.backupId = backupId
        self.transactionId = transactionId
        self.gameId = gameId
        self.configPath = configPath
        self.originalSHA256 = originalSHA256
        self.originalInode = originalInode
        self.originalPermissionsMode = originalPermissionsMode
        self.backupFilePath = backupFilePath
        self.backupSHA256 = backupSHA256
        self.createdAtUTC = createdAtUTC
    }
}

public enum TransactionApprovalState: String, Codable, Sendable, Equatable {
    case pendingApproval = "pending_approval"
    case approved = "approved"
    case rejected = "rejected"
}

public enum ConfigurationTransactionState: String, Codable, Sendable, Equatable {
    case planned = "planned"
    case applying = "applying"
    case appliedVerified = "applied_verified"
    case restoring = "restoring"
    case restoredVerified = "restored_verified"
    case conflictDetected = "conflict_detected"
    case failedClosed = "failed_closed"
    case recoveryRequired = "recovery_required"
}

public struct PersistedOptimizationTransaction: Codable, Sendable, Equatable {
    public let transactionId: String
    public let gameId: String
    public let adapterId: String
    public let configPath: String
    public let originalFileInode: UInt64
    public let originalSHA256: String
    public let originalSettingsJSON: String
    public let proposedSettingsJSON: String
    public let exactDiffJSON: String
    public var resultingSHA256: String?
    public var resultingInode: UInt64?
    public var approvalState: TransactionApprovalState
    public var backupId: String?
    public var transactionState: ConfigurationTransactionState
    public var verificationDetail: String?
    public var restorationStatus: String?
    public let createdAtUTC: String
    public var updatedAtUTC: String

    public init(
        transactionId: String,
        gameId: String,
        adapterId: String,
        configPath: String,
        originalFileInode: UInt64,
        originalSHA256: String,
        originalSettingsJSON: String,
        proposedSettingsJSON: String,
        exactDiffJSON: String,
        resultingSHA256: String? = nil,
        resultingInode: UInt64? = nil,
        approvalState: TransactionApprovalState = .pendingApproval,
        backupId: String? = nil,
        transactionState: ConfigurationTransactionState = .planned,
        verificationDetail: String? = nil,
        restorationStatus: String? = nil,
        createdAtUTC: String,
        updatedAtUTC: String
    ) {
        self.transactionId = transactionId
        self.gameId = gameId
        self.adapterId = adapterId
        self.configPath = configPath
        self.originalFileInode = originalFileInode
        self.originalSHA256 = originalSHA256
        self.originalSettingsJSON = originalSettingsJSON
        self.proposedSettingsJSON = proposedSettingsJSON
        self.exactDiffJSON = exactDiffJSON
        self.resultingSHA256 = resultingSHA256
        self.resultingInode = resultingInode
        self.approvalState = approvalState
        self.backupId = backupId
        self.transactionState = transactionState
        self.verificationDetail = verificationDetail
        self.restorationStatus = restorationStatus
        self.createdAtUTC = createdAtUTC
        self.updatedAtUTC = updatedAtUTC
    }
}

public struct PersistedRestorationRecord: Codable, Sendable, Equatable {
    public let restorationId: String
    public let transactionId: String
    public let backupId: String
    public let status: String
    public let detail: String
    public let verifiedSHA256: String?
    public let createdAtUTC: String

    public init(
        restorationId: String,
        transactionId: String,
        backupId: String,
        status: String,
        detail: String,
        verifiedSHA256: String? = nil,
        createdAtUTC: String
    ) {
        self.restorationId = restorationId
        self.transactionId = transactionId
        self.backupId = backupId
        self.status = status
        self.detail = detail
        self.verifiedSHA256 = verifiedSHA256
        self.createdAtUTC = createdAtUTC
    }
}
