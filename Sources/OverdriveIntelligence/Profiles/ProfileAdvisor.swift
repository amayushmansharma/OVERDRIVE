import Foundation
import OverdriveCore
import OverdriveGames

public enum ConsumerProfileKind: String, Codable, Sendable, Equatable, CaseIterable {
    case silent = "silent"
    case balanced = "balanced"
    case performance = "performance"
    case custom = "custom"
}

public enum ProfileEvidenceStatus: String, Codable, Sendable, Equatable {
    case verifiedAdapter = "verified_adapter"
    case experimental = "experimental"
    case advisoryOnly = "advisory_only"
    case unavailable = "unavailable"
}

public struct ConsumerProfileDescriptor: Codable, Sendable, Equatable, Identifiable {
    public var id: String { kind.rawValue }
    public let kind: ConsumerProfileKind
    public let displayName: String
    public let summary: String
    public let evidenceStatus: ProfileEvidenceStatus
    public let disclosure: String

    public init(
        kind: ConsumerProfileKind,
        displayName: String,
        summary: String,
        evidenceStatus: ProfileEvidenceStatus,
        disclosure: String
    ) {
        self.kind = kind
        self.displayName = displayName
        self.summary = summary
        self.evidenceStatus = evidenceStatus
        self.disclosure = disclosure
    }
}

public enum RecommendationConfidence: String, Codable, Sendable, Equatable {
    case verifiedEvidence = "verified_evidence"
    case pilotObservational = "pilot_observational"
    case advisoryOnly = "advisory_only"
    case unsupported = "unsupported"
}

public struct OptimizationRecommendation: Codable, Sendable, Equatable, Identifiable {
    public var id: String { recommendationId }
    public let recommendationId: String
    public let applicableGameId: String
    public let applicableHardware: String
    public let applicableOSEnvironment: String
    public let proposedAction: String
    public let reason: String
    public let expectedTradeOff: String
    public let evidenceReferences: [String]
    public let confidence: RecommendationConfidence
    public let safetyRestrictions: [String]
    public let requiresUserApproval: Bool
    public let isReversible: Bool
    public let requiredCapability: String
    public let automaticApplicationSupported: Bool

    public init(
        recommendationId: String,
        applicableGameId: String,
        applicableHardware: String,
        applicableOSEnvironment: String,
        proposedAction: String,
        reason: String,
        expectedTradeOff: String,
        evidenceReferences: [String],
        confidence: RecommendationConfidence,
        safetyRestrictions: [String],
        requiresUserApproval: Bool,
        isReversible: Bool,
        requiredCapability: String,
        automaticApplicationSupported: Bool
    ) {
        self.recommendationId = recommendationId
        self.applicableGameId = applicableGameId
        self.applicableHardware = applicableHardware
        self.applicableOSEnvironment = applicableOSEnvironment
        self.proposedAction = proposedAction
        self.reason = reason
        self.expectedTradeOff = expectedTradeOff
        self.evidenceReferences = evidenceReferences
        self.confidence = confidence
        self.safetyRestrictions = safetyRestrictions
        self.requiresUserApproval = requiresUserApproval
        self.isReversible = isReversible
        self.requiredCapability = requiredCapability
        self.automaticApplicationSupported = automaticApplicationSupported
    }
}

public enum ProfileCatalog {
    public static func profiles(for game: UniversalGameIdentity?) -> [ConsumerProfileDescriptor] {
        let hasCyberpunk = game?.adapterId == "cyberpunk2077"
        return [
            ConsumerProfileDescriptor(
                kind: .silent,
                displayName: "Silent",
                summary: "Targets conservative frame limits where supported. Reduced power, heat, or fan noise is NOT claimed without hardware-specific proof.",
                evidenceStatus: hasCyberpunk ? .experimental : .advisoryOnly,
                disclosure: hasCyberpunk
                    ? "Experimental on Cyberpunk 2077: E3-06 60 FPS cap capped base rendered frames (min 16.65 ms) while full-run power reduction remained unverified."
                    : "Advisory-only: no automatic game configuration writes are supported for this title."
            ),
            ConsumerProfileDescriptor(
                kind: .balanced,
                displayName: "Balanced",
                summary: "Preserves verified baseline graphics settings while monitoring session readiness and tail frame consistency.",
                evidenceStatus: hasCyberpunk ? .verifiedAdapter : .advisoryOnly,
                disclosure: hasCyberpunk
                    ? "Verified Cyberpunk 2077 baseline (1800x1125, MetalFX Auto, FSR3 FG): ~47.85 rendered / ~95.70 presentation FPS across E3-02."
                    : "Universal system monitoring & Session Readiness active; game-specific settings remain under user control."
            ),
            ConsumerProfileDescriptor(
                kind: .performance,
                displayName: "Performance",
                summary: "Removes artificial FPS caps where supported and highlights thermal/memory headroom requirements.",
                evidenceStatus: hasCyberpunk ? .verifiedAdapter : .advisoryOnly,
                disclosure: hasCyberpunk
                    ? "Discloses FSR3 Frame Generation trade-off: presentation FPS (~96) is 2x rendered FPS (~48) and increases sensitivity to sustained thermal buildup."
                    : "Advisory-only: OVERDRIVE will not modify settings for unsupported games."
            ),
            ConsumerProfileDescriptor(
                kind: .custom,
                displayName: "Custom",
                summary: "User-defined settings tracked via canonical configuration hashing and reversible backups where supported.",
                evidenceStatus: hasCyberpunk ? .verifiedAdapter : .unavailable,
                disclosure: hasCyberpunk
                    ? "Full snapshot, diff, backup, and verified restoration supported via Cyberpunk adapter."
                    : "Custom game config editing is unavailable without a verified adapter."
            )
        ]
    }
}

/// Evidence-bound recommendation generator. Never turns pilots into universal promises.
public enum ProfileAdvisor {
    public static func recommend(
        for game: UniversalGameIdentity,
        readiness: SessionReadinessAssessment?,
        host: HostHardwareProfile = CapabilityRegistry.detectHostProfile(),
        selectedProfile: ConsumerProfileKind = .balanced
    ) -> [OptimizationRecommendation] {
        var recs: [OptimizationRecommendation] = []

        // 1. Hardware / Session Readiness Advisories (universal for ALL games)
        if let r = readiness {
            if r.lowPowerModeEnabled {
                recs.append(OptimizationRecommendation(
                    recommendationId: "system.disable_low_power_mode",
                    applicableGameId: game.gameId,
                    applicableHardware: "Apple Silicon Mac",
                    applicableOSEnvironment: "macOS 14+",
                    proposedAction: "Disable macOS Low Power Mode before gaming.",
                    reason: "Low Power Mode is currently active and caps system performance headroom.",
                    expectedTradeOff: "Higher energy draw while plugged in or on battery.",
                    evidenceReferences: ["ProcessInfo.isLowPowerModeEnabled"],
                    confidence: .advisoryOnly,
                    safetyRestrictions: ["User must toggle in System Settings; OVERDRIVE never modifies macOS power settings automatically."],
                    requiresUserApproval: true,
                    isReversible: true,
                    requiredCapability: "power.low_power_mode",
                    automaticApplicationSupported: false
                ))
            }
            if r.thermalState == "serious" || r.thermalState == "critical" {
                recs.append(OptimizationRecommendation(
                    recommendationId: "thermal.reduce_workload",
                    applicableGameId: game.gameId,
                    applicableHardware: host.modelIdentifier,
                    applicableOSEnvironment: host.osVersionString,
                    proposedAction: "Pause or lower workload until thermal pressure returns toward nominal.",
                    reason: "Current thermal state is '\(r.thermalState)', indicating active thermal pressure.",
                    expectedTradeOff: "Shorter continuous play session during cooldown.",
                    evidenceReferences: ["Foundation.ProcessInfo.thermalState", "E3-03_r3_thermal_gate"],
                    confidence: .verifiedEvidence,
                    safetyRestrictions: ["Never overrides Apple thermal management or modifies fan curves."],
                    requiresUserApproval: true,
                    isReversible: true,
                    requiredCapability: "thermal.state",
                    automaticApplicationSupported: false
                ))
            }
        }

        // 2. Game-specific evidence-bounded recommendations
        if game.adapterId == "cyberpunk2077" {
            let isRefHardware = (host.modelIdentifier == "Mac17,2" && host.osBuild == "25G332")
            let hwNote = isRefHardware ? "Mac17,2 (M5 16 GB)" : "\(host.modelIdentifier) (untested reference extension)"
            let osNote = isRefHardware ? "macOS 26.7.2 (Build 25G332)" : "\(host.osVersionString) (Build \(host.osBuild))"

            recs.append(OptimizationRecommendation(
                recommendationId: "cyberpunk2077.fsr3_framegen_disclosure",
                applicableGameId: game.gameId,
                applicableHardware: hwNote,
                applicableOSEnvironment: osNote,
                proposedAction: selectedProfile == .performance
                    ? "Keep MetalFX Auto + FSR3 Frame Generation enabled for ~95.7 presentation FPS, or disable FSR3 FG if native input cadence is preferred."
                    : "Review FSR3 Frame Generation trade-off (~47.85 rendered vs ~95.70 presentation FPS).",
                reason: "E3-01 and E3-02 proved 2:1 frame accounting where ~95.7 presentation FPS corresponds to ~47.85 rendered frames/s (1% low ~36.1 FPS, 5.63% noise floor).",
                expectedTradeOff: "Enabling FSR3 FG doubles visual smoothness but retains ~48 FPS base render latency; disabling halves presentation FPS.",
                evidenceReferences: ["E3-01_active_3d_r2", "E3-02_baseline_locked_1hz"],
                confidence: isRefHardware ? .verifiedEvidence : .pilotObservational,
                safetyRestrictions: ["Game must be closed before applying any config transaction."],
                requiresUserApproval: true,
                isReversible: true,
                requiredCapability: "adapter.cyberpunk2077.config",
                automaticApplicationSupported: false
            ))

            recs.append(OptimizationRecommendation(
                recommendationId: "cyberpunk2077.fps_cap_60_experimental",
                applicableGameId: game.gameId,
                applicableHardware: hwNote,
                applicableOSEnvironment: osNote,
                proposedAction: "Optionally cap MaximumFPS_Value to 60 (experimental cap; caps base rendered frames only).",
                reason: "In E3-06, capping MaximumFPS_Value=60 constrained peak base rendered frames at 16.65 ms (60.06 FPS) while FSR3 presentation averaged 94.02 FPS.",
                expectedTradeOff: "Caps peak rendered frames above 60 FPS (-2.08% avg FPS in 1-run pilot). CPU+GPU energy savings remain UNVERIFIED because E3-06 capped power telemetry was interrupted at 9.46% coverage.",
                evidenceReferences: ["E3-06_cap_60_r1_benchmark_only"],
                confidence: .pilotObservational,
                safetyRestrictions: [
                    "Must NOT be presented as proven power or fan-noise reduction.",
                    "Requires explicit user approval and game closure before modifying UserSettings.json."
                ],
                requiresUserApproval: true,
                isReversible: true,
                requiredCapability: "adapter.cyberpunk2077.config",
                automaticApplicationSupported: true
            ))
        } else {
            // 3. Unsupported / Universal games (§16)
            recs.append(OptimizationRecommendation(
                recommendationId: "universal.monitoring_only_disclosure",
                applicableGameId: game.gameId,
                applicableHardware: host.modelIdentifier,
                applicableOSEnvironment: host.osVersionString,
                proposedAction: "Use universal telemetry monitoring, Session Readiness advisories, and manual session comparison.",
                reason: "No verified optimization adapter exists for \(game.displayName) (\(game.runtimeClassification.rawValue)). Live FPS and in-game settings tuning are unavailable.",
                expectedTradeOff: "Game configuration remains fully manual; no settings files will be touched.",
                evidenceReferences: ["Phase4_Universal_Contract"],
                confidence: .unsupported,
                safetyRestrictions: ["Read-only monitoring only; configuration writing is disabled without a verified adapter."],
                requiresUserApproval: false,
                isReversible: true,
                requiredCapability: "telemetry.universal",
                automaticApplicationSupported: false
            ))
        }

        return recs
    }
}
