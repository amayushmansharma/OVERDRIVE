import Foundation
import OverdriveCore

public enum GameRuntimeClassification: String, Codable, Sendable, Equatable {
    case nativeMacOS = "native_macos"
    case macAppStore = "mac_app_store"
    case steam = "steam"
    case standaloneApp = "standalone_app"
    case wine = "wine"
    case crossOver = "crossover"
    case whisky = "whisky"
    case translationLayerOther = "translation_layer_other"
    case emulator = "emulator"
    case customUnknown = "custom_unknown"
}

public enum GameLauncherClassification: String, Codable, Sendable, Equatable {
    case directAppBundle = "direct_app_bundle"
    case steam = "steam"
    case epicGames = "epic_games"
    case gogGalaxy = "gog_galaxy"
    case crossOver = "crossover"
    case whisky = "whisky"
    case wineCLI = "wine_cli"
    case emulatorFrontend = "emulator_frontend"
    case manualSelection = "manual_selection"
    case unknown = "unknown"
}

public struct UniversalProcessIdentity: Codable, Sendable, Equatable {
    public let pid: Int32
    public let ppid: Int32?
    public let startTimeSec: UInt64?
    public let startTimeUsec: UInt64?
    public let executablePath: String?
    public let executableName: String?
    public let bundleIdentifier: String?

    public init(
        pid: Int32,
        ppid: Int32? = nil,
        startTimeSec: UInt64? = nil,
        startTimeUsec: UInt64? = nil,
        executablePath: String? = nil,
        executableName: String? = nil,
        bundleIdentifier: String? = nil
    ) {
        self.pid = pid
        self.ppid = ppid
        self.startTimeSec = startTimeSec
        self.startTimeUsec = startTimeUsec
        self.executablePath = executablePath
        self.executableName = executableName
        self.bundleIdentifier = bundleIdentifier
    }

    public func matchesProcess(_ other: UniversalProcessIdentity) -> Bool {
        pid == other.pid && startTimeSec == other.startTimeSec && startTimeUsec == other.startTimeUsec
    }
}

public struct AssociatedProcessMember: Codable, Sendable, Equatable {
    public let pid: Int32
    public let ppid: Int32?
    public let executableName: String
    public let bundleIdentifier: String?
    public let role: String

    public init(
        pid: Int32,
        ppid: Int32?,
        executableName: String,
        bundleIdentifier: String? = nil,
        role: String
    ) {
        self.pid = pid
        self.ppid = ppid
        self.executableName = executableName
        self.bundleIdentifier = bundleIdentifier
        self.role = role
    }
}

public struct GameCapabilitiesSet: Codable, Sendable, Equatable {
    public let universalSystemMonitoring: Bool
    public let sessionReadinessAdvisory: Bool
    public let manualProcessAttachment: Bool
    public let adapterConfigRead: Bool
    public let adapterBenchmarkParse: Bool
    public let adapterConfigWrite: Bool
    /// Live FPS hooking is excluded on macOS; only verified benchmark/log parsing is supported.
    public let liveFPSAvailable: Bool

    public static let universalOnly = GameCapabilitiesSet(
        universalSystemMonitoring: true,
        sessionReadinessAdvisory: true,
        manualProcessAttachment: true,
        adapterConfigRead: false,
        adapterBenchmarkParse: false,
        adapterConfigWrite: false,
        liveFPSAvailable: false
    )

    public init(
        universalSystemMonitoring: Bool = true,
        sessionReadinessAdvisory: Bool = true,
        manualProcessAttachment: Bool = true,
        adapterConfigRead: Bool = false,
        adapterBenchmarkParse: Bool = false,
        adapterConfigWrite: Bool = false,
        liveFPSAvailable: Bool = false
    ) {
        self.universalSystemMonitoring = universalSystemMonitoring
        self.sessionReadinessAdvisory = sessionReadinessAdvisory
        self.manualProcessAttachment = manualProcessAttachment
        self.adapterConfigRead = adapterConfigRead
        self.adapterBenchmarkParse = adapterBenchmarkParse
        self.adapterConfigWrite = adapterConfigWrite
        self.liveFPSAvailable = liveFPSAvailable
    }
}

public enum GameInstallationStatus: String, Codable, Sendable, Equatable {
    case installed = "installed"
    case runningUninstalled = "running_uninstalled"
    case notInstalled = "not_installed"
    case permissionRestricted = "permission_restricted"
}

public struct UniversalGameIdentity: Codable, Sendable, Equatable, Identifiable {
    public var id: String { gameId }
    public let gameId: String
    public let displayName: String
    public let bundleIdentifier: String?
    public let applicationPath: String?
    public let executablePath: String?
    public let executableName: String?
    public let runtimeClassification: GameRuntimeClassification
    public let launcherClassification: GameLauncherClassification
    public let installationStatus: GameInstallationStatus
    public let runningStatus: GameDetectionStatus
    public let processIdentity: UniversalProcessIdentity?
    public let associatedProcessGroup: [AssociatedProcessMember]
    public let detectionConfidence: DetectionConfidence
    public let detectionEvidence: [String]
    public let adapterId: String?
    public let adapterAvailable: Bool
    public let runtimeIntegrationVerified: Bool
    public let supportedCapabilities: GameCapabilitiesSet
    public let isCustomRegistered: Bool
    public let attributionNote: String

    public init(
        gameId: String,
        displayName: String,
        bundleIdentifier: String? = nil,
        applicationPath: String? = nil,
        executablePath: String? = nil,
        executableName: String? = nil,
        runtimeClassification: GameRuntimeClassification,
        launcherClassification: GameLauncherClassification,
        installationStatus: GameInstallationStatus,
        runningStatus: GameDetectionStatus,
        processIdentity: UniversalProcessIdentity? = nil,
        associatedProcessGroup: [AssociatedProcessMember] = [],
        detectionConfidence: DetectionConfidence,
        detectionEvidence: [String],
        adapterId: String? = nil,
        adapterAvailable: Bool = false,
        runtimeIntegrationVerified: Bool = false,
        supportedCapabilities: GameCapabilitiesSet = .universalOnly,
        isCustomRegistered: Bool = false,
        attributionNote: String
    ) {
        self.gameId = gameId
        self.displayName = displayName
        self.bundleIdentifier = bundleIdentifier
        self.applicationPath = applicationPath
        self.executablePath = executablePath
        self.executableName = executableName
        self.runtimeClassification = runtimeClassification
        self.launcherClassification = launcherClassification
        self.installationStatus = installationStatus
        self.runningStatus = runningStatus
        self.processIdentity = processIdentity
        self.associatedProcessGroup = associatedProcessGroup
        self.detectionConfidence = detectionConfidence
        self.detectionEvidence = detectionEvidence
        self.adapterId = adapterId
        self.adapterAvailable = adapterAvailable
        self.runtimeIntegrationVerified = runtimeIntegrationVerified
        self.supportedCapabilities = supportedCapabilities
        self.isCustomRegistered = isCustomRegistered
        self.attributionNote = attributionNote
    }
}

public struct CustomGameRegistration: Codable, Sendable, Equatable, Identifiable {
    public var id: String { gameId }
    public let gameId: String
    public var displayName: String
    public let bundleIdentifier: String?
    public let applicationPath: String?
    public let executablePath: String?
    public let executableName: String?
    public let runtimeClassification: GameRuntimeClassification
    public let launcherClassification: GameLauncherClassification
    public let createdAtUTC: String
    public var updatedAtUTC: String

    public init(
        gameId: String,
        displayName: String,
        bundleIdentifier: String? = nil,
        applicationPath: String? = nil,
        executablePath: String? = nil,
        executableName: String? = nil,
        runtimeClassification: GameRuntimeClassification = .customUnknown,
        launcherClassification: GameLauncherClassification = .manualSelection,
        createdAtUTC: String,
        updatedAtUTC: String
    ) {
        self.gameId = gameId
        self.displayName = displayName
        self.bundleIdentifier = bundleIdentifier
        self.applicationPath = applicationPath
        self.executablePath = executablePath
        self.executableName = executableName
        self.runtimeClassification = runtimeClassification
        self.launcherClassification = launcherClassification
        self.createdAtUTC = createdAtUTC
        self.updatedAtUTC = updatedAtUTC
    }
}

public struct SteamInstalledAppManifest: Codable, Sendable, Equatable {
    public let appId: String
    public let name: String
    public let installDirName: String
    public let installPath: String
}

public struct TranslationBottleInfo: Codable, Sendable, Equatable {
    public let runtime: GameRuntimeClassification
    public let bottleName: String
    public let bottlePath: String
}

/// Pure, bounded Valve VDF / ACF parser (no regex or shell execution).
public enum ValveVDFParser {
    public static func extractKeyValues(from content: String, maxLines: Int = 5000) -> [(key: String, value: String)] {
        var out: [(String, String)] = []
        let lines = content.split(separator: "\n", maxSplits: maxLines, omittingEmptySubsequences: true)
        for lineSub in lines.prefix(maxLines) {
            let tokens = parseQuotedTokens(String(lineSub))
            if tokens.count >= 2 {
                out.append((tokens[0], tokens[1]))
            }
        }
        return out
    }

    public static func parseSteamLibraryPaths(vdfContent: String) -> [String] {
        var paths: [String] = []
        for (k, v) in extractKeyValues(from: vdfContent) {
            if k == "path" && !v.isEmpty && !paths.contains(v) {
                paths.append(v)
            }
        }
        return paths
    }

    public static func parseAppManifest(acfContent: String, libraryRootPath: String) -> SteamInstalledAppManifest? {
        var appId: String?
        var name: String?
        var installDir: String?
        for (k, v) in extractKeyValues(from: acfContent) {
            switch k.lowercased() {
            case "appid": appId = v
            case "name": name = v
            case "installdir": installDir = v
            default: break
            }
        }
        guard let id = appId, let title = name, let dir = installDir, !id.isEmpty, !title.isEmpty else {
            return nil
        }
        let fullInstall = URL(fileURLWithPath: libraryRootPath)
            .appendingPathComponent("steamapps/common", isDirectory: true)
            .appendingPathComponent(dir, isDirectory: true).path
        return SteamInstalledAppManifest(appId: id, name: title, installDirName: dir, installPath: fullInstall)
    }

    private static func parseQuotedTokens(_ line: String) -> [String] {
        var tokens: [String] = []
        var i = line.startIndex
        while i < line.endIndex {
            if line[i] == "\"" {
                i = line.index(after: i)
                var val = ""
                var escaped = false
                while i < line.endIndex {
                    let ch = line[i]
                    if escaped {
                        val.append(ch)
                        escaped = false
                    } else if ch == "\\" {
                        escaped = true
                    } else if ch == "\"" {
                        break
                    } else {
                        val.append(ch)
                    }
                    i = line.index(after: i)
                }
                tokens.append(val)
            }
            if i < line.endIndex {
                i = line.index(after: i)
            }
        }
        return tokens
    }
}
