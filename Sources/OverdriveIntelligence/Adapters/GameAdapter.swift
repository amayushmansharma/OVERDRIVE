import CommonCrypto
import Foundation
import OverdriveBenchmark
import OverdriveCore
import OverdriveGames

public struct ConfigSettingUpdate: Codable, Sendable, Equatable {
    public let groupName: String
    public let optionName: String
    public let newValue: ConfigSettingValue

    public init(groupName: String, optionName: String, newValue: ConfigSettingValue) {
        self.groupName = groupName
        self.optionName = optionName
        self.newValue = newValue
    }
}

public struct AdapterConfigSnapshot: Codable, Sendable, Equatable {
    public let adapterId: String
    public let sourcePath: String
    public let schemaVersion: String
    public let canonicalSettingsSHA256: String
    public let fullCanonicalSHA256: String
    public let rawFileSHA256: String
    public let optionsByGroup: [String: [ConfigOptionSnapshot]]

    public init(
        adapterId: String,
        sourcePath: String,
        schemaVersion: String,
        canonicalSettingsSHA256: String,
        fullCanonicalSHA256: String,
        rawFileSHA256: String,
        optionsByGroup: [String: [ConfigOptionSnapshot]]
    ) {
        self.adapterId = adapterId
        self.sourcePath = sourcePath
        self.schemaVersion = schemaVersion
        self.canonicalSettingsSHA256 = canonicalSettingsSHA256
        self.fullCanonicalSHA256 = fullCanonicalSHA256
        self.rawFileSHA256 = rawFileSHA256
        self.optionsByGroup = optionsByGroup
    }
}

public struct AdapterSupportedOptionSpec: Codable, Sendable, Equatable {
    public let groupName: String
    public let optionName: String
    public let valueKind: String
    public let minIntValue: Int64?
    public let maxIntValue: Int64?
    public let allowedStringValues: [String]?
    public let description: String

    public init(
        groupName: String,
        optionName: String,
        valueKind: String,
        minIntValue: Int64? = nil,
        maxIntValue: Int64? = nil,
        allowedStringValues: [String]? = nil,
        description: String
    ) {
        self.groupName = groupName
        self.optionName = optionName
        self.valueKind = valueKind
        self.minIntValue = minIntValue
        self.maxIntValue = maxIntValue
        self.allowedStringValues = allowedStringValues
        self.description = description
    }
}

public protocol GameAdapter: Sendable {
    var adapterId: String { get }
    var displayName: String { get }
    var supportedCapabilities: GameCapabilitiesSet { get }
    var supportedSettingSpecs: [AdapterSupportedOptionSpec] { get }

    func discoverConfigPath(for game: UniversalGameIdentity, homeDirectory: URL) -> String?
    func readConfigSnapshot(atPath path: String) throws -> AdapterConfigSnapshot
    func validateUpdates(_ updates: [ConfigSettingUpdate], against snapshot: AdapterConfigSnapshot) throws
    func renderUpdatedConfiguration(rawText: String, updates: [ConfigSettingUpdate]) throws -> String
    func discoverBenchmarks(for game: UniversalGameIdentity, homeDirectory: URL) -> [DiscoveredBenchmarkRun]
    func parseBenchmark(atDirectory directory: String) throws -> BenchmarkAnalysisReport
}

/// Default adapter for any game not in the verified adapter registry (§16, §17).
/// Supports universal telemetry, readiness, and session tracking cleanly while refusing fictional config writes.
public struct UniversalFallbackAdapter: GameAdapter {
    public let adapterId = "universal.generic"
    public let displayName = "Universal System Monitoring Adapter"
    public let supportedCapabilities = GameCapabilitiesSet.universalOnly
    public let supportedSettingSpecs: [AdapterSupportedOptionSpec] = []

    public init() {}

    public func discoverConfigPath(for game: UniversalGameIdentity, homeDirectory: URL) -> String? { nil }

    public func readConfigSnapshot(atPath path: String) throws -> AdapterConfigSnapshot {
        throw OverdriveError.unsupportedCapability("Configuration snapshotting is unavailable for unadapted games (\(path))")
    }

    public func validateUpdates(_ updates: [ConfigSettingUpdate], against snapshot: AdapterConfigSnapshot) throws {
        throw OverdriveError.unsupportedCapability("Configuration modifications are unsupported without a verified game adapter")
    }

    public func renderUpdatedConfiguration(rawText: String, updates: [ConfigSettingUpdate]) throws -> String {
        throw OverdriveError.unsupportedCapability("Configuration writing is unsupported without a verified game adapter")
    }

    public func discoverBenchmarks(for game: UniversalGameIdentity, homeDirectory: URL) -> [DiscoveredBenchmarkRun] { [] }

    public func parseBenchmark(atDirectory directory: String) throws -> BenchmarkAnalysisReport {
        throw OverdriveError.unsupportedCapability("Built-in benchmark parsing requires a verified game adapter")
    }
}

/// Verified adapter for Cyberpunk 2077 (macOS 2.31+ tested schema).
public struct Cyberpunk2077Adapter: GameAdapter {
    public let adapterId = "cyberpunk2077"
    public let displayName = "Cyberpunk 2077"
    public let supportedCapabilities = GameCapabilitiesSet(
        universalSystemMonitoring: true,
        sessionReadinessAdvisory: true,
        manualProcessAttachment: true,
        adapterConfigRead: true,
        adapterBenchmarkParse: true,
        adapterConfigWrite: true,
        liveFPSAvailable: false
    )

    public let supportedSettingSpecs: [AdapterSupportedOptionSpec] = [
        AdapterSupportedOptionSpec(
            groupName: "/video/display",
            optionName: "MaximumFPS_OnOff",
            valueKind: "bool",
            description: "Enables or disables the in-game rendered FPS limiter."
        ),
        AdapterSupportedOptionSpec(
            groupName: "/video/display",
            optionName: "MaximumFPS_Value",
            valueKind: "int",
            minIntValue: 10,
            maxIntValue: 240,
            description: "In-game FPS clamp (validated 10..240; caps rendered base frames under FSR3 FG)."
        ),
        AdapterSupportedOptionSpec(
            groupName: "/graphics/presets",
            optionName: "FSR3_FrameGeneration",
            valueKind: "bool",
            description: "Enables AMD FSR 3.1 Frame Generation (2:1 output presentation cadence)."
        ),
        AdapterSupportedOptionSpec(
            groupName: "/graphics/presets",
            optionName: "ResolutionScaling",
            valueKind: "string",
            allowedStringValues: ["Off", "FSR2", "FSR3", "MetalFX"],
            description: "Selects spatial/temporal upscaler."
        )
    ]

    public init() {}

    public func discoverConfigPath(for game: UniversalGameIdentity, homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> String? {
        let candidate = homeDirectory
            .appendingPathComponent("Library/Containers/com.cdprojektred.cyberpunk/Data/Library/Application Support/CD Projekt Red/Cyberpunk 2077/UserSettings.json")
            .path
        return FileManager.default.fileExists(atPath: candidate) ? candidate : nil
    }

    public func readConfigSnapshot(atPath path: String) throws -> AdapterConfigSnapshot {
        let snap = try CyberpunkConfigSnapshot.capture(fromPath: path)
        return AdapterConfigSnapshot(
            adapterId: adapterId,
            sourcePath: snap.sourcePath,
            schemaVersion: snap.settingsVersion.map(String.init) ?? "unknown",
            canonicalSettingsSHA256: snap.canonicalSettingsSHA256,
            fullCanonicalSHA256: snap.fullCanonicalSHA256,
            rawFileSHA256: snap.rawFileSHA256,
            optionsByGroup: snap.renderingGroups
        )
    }

    public func validateUpdates(_ updates: [ConfigSettingUpdate], against snapshot: AdapterConfigSnapshot) throws {
        guard !updates.isEmpty else {
            throw OverdriveError.invalidArgument("Configuration transaction requires at least one update")
        }
        guard snapshot.schemaVersion != "unknown" else {
            throw OverdriveError.malformedBenchmark("Incompatible Cyberpunk UserSettings.json schema version (missing version field)")
        }

        for upd in updates {
            guard let spec = supportedSettingSpecs.first(where: { $0.groupName == upd.groupName && $0.optionName == upd.optionName }) else {
                throw OverdriveError.unsupportedCapability("Option \(upd.groupName)/\(upd.optionName) is not in the Cyberpunk 2077 safe editable allowlist")
            }
            guard let groupOptions = snapshot.optionsByGroup[upd.groupName],
                  groupOptions.contains(where: { $0.name == upd.optionName }) else {
                throw OverdriveError.malformedBenchmark("Expected option \(upd.groupName)/\(upd.optionName) missing from configuration file")
            }

            switch (spec.valueKind, upd.newValue) {
            case ("bool", .boolean):
                break
            case ("int", .integer(let v)):
                if let mn = spec.minIntValue, v < mn {
                    throw OverdriveError.invalidArgument("\(upd.optionName) value \(v) below minimum \(mn)")
                }
                if let mx = spec.maxIntValue, v > mx {
                    throw OverdriveError.invalidArgument("\(upd.optionName) value \(v) exceeds maximum \(mx)")
                }
            case ("string", .string(let s)):
                if let allowed = spec.allowedStringValues, !allowed.contains(s) {
                    throw OverdriveError.invalidArgument("\(upd.optionName) value '\(s)' not in allowed set \(allowed)")
                }
            default:
                throw OverdriveError.invalidArgument("Type mismatch for \(upd.optionName): expected \(spec.valueKind)")
            }
        }
    }

    public func renderUpdatedConfiguration(rawText: String, updates: [ConfigSettingUpdate]) throws -> String {
        let parsedRoot = try StrictJSONParser.parse(rawText)
        guard case .object = parsedRoot else {
            throw OverdriveError.malformedBenchmark("Malformed Cyberpunk UserSettings.json root structure")
        }
        guard let data = rawText.data(using: .utf8),
              var rootObj = try JSONSerialization.jsonObject(with: data, options: [.mutableContainers]) as? [String: Any],
              var groups = rootObj["data"] as? [[String: Any]] else {
            throw OverdriveError.malformedBenchmark("Malformed Cyberpunk UserSettings.json root structure")
        }

        for upd in updates {
            var found = false
            for gIdx in 0..<groups.count {
                guard let gname = groups[gIdx]["group_name"] as? String, gname == upd.groupName else { continue }
                guard var options = groups[gIdx]["options"] as? [[String: Any]] else { continue }
                for oIdx in 0..<options.count {
                    guard let oname = options[oIdx]["name"] as? String, oname == upd.optionName else { continue }
                    options[oIdx]["value"] = jsonFoundationValue(upd.newValue)
                    groups[gIdx]["options"] = options
                    found = true
                    break
                }
                if found { break }
            }
            if !found {
                throw OverdriveError.malformedBenchmark("Option \(upd.groupName)/\(upd.optionName) disappeared during serialization")
            }
        }

        rootObj["data"] = groups
        let outData = try JSONSerialization.data(withJSONObject: rootObj, options: [.prettyPrinted, .sortedKeys])
        guard let outStr = String(data: outData, encoding: .utf8) else {
            throw OverdriveError.malformedBenchmark("Failed to encode updated UserSettings.json as UTF-8")
        }
        return outStr + "\n"
    }

    public func discoverBenchmarks(for game: UniversalGameIdentity, homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> [DiscoveredBenchmarkRun] {
        guard let def = GameRegistry.verifiedGames.first(where: { $0.gameId == game.gameId || $0.gameId == adapterId }),
              let dir = GameRegistry.dynamicBenchmarkDirectory(for: def, homeDirectory: homeDirectory) else {
            return []
        }
        return (try? BenchmarkDiscovery.discoverRuns(in: dir)) ?? []
    }

    public func parseBenchmark(atDirectory directory: String) throws -> BenchmarkAnalysisReport {
        try BenchmarkAnalyzer.analyzeDirectory(directory)
    }

    private func jsonFoundationValue(_ val: ConfigSettingValue) -> Any {
        switch val {
        case .string(let s): return s
        case .integer(let i): return NSNumber(value: i)
        case .number(let d): return NSNumber(value: d)
        case .boolean(let b): return NSNumber(value: b)
        case .null: return NSNull()
        }
    }
}

public final class GameAdapterRegistry: @unchecked Sendable {
    private let adapters: [String: GameAdapter]
    private let fallback = UniversalFallbackAdapter()

    public init(adapters: [GameAdapter] = [Cyberpunk2077Adapter()]) {
        var map: [String: GameAdapter] = [:]
        for a in adapters {
            map[a.adapterId] = a
        }
        self.adapters = map
    }

    public func adapter(for game: UniversalGameIdentity?) -> GameAdapter {
        guard let aid = game?.adapterId, let found = adapters[aid] else {
            return fallback
        }
        return found
    }

    public func adapter(withId adapterId: String?) -> GameAdapter {
        guard let aid = adapterId, let found = adapters[aid] else {
            return fallback
        }
        return found
    }

    public var verifiedAdapterIDs: Set<String> {
        Set(adapters.keys)
    }
}
