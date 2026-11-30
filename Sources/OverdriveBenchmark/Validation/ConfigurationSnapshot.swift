import CommonCrypto
import Foundation
import OverdriveCore

public enum ConfigSettingValue: Codable, Sendable, Equatable {
    case string(String)
    case integer(Int64)
    case number(Double)
    case boolean(Bool)
    case null

    public var displayString: String {
        switch self {
        case .string(let s): return s
        case .integer(let i): return String(i)
        case .number(let d): return String(format: "%.6g", d)
        case .boolean(let b): return b ? "true" : "false"
        case .null: return "null"
        }
    }

    /// Deterministic canonical token for hashing and equality checks.
    public var canonicalToken: String {
        switch self {
        case .string(let s): return "s:\(s)"
        case .integer(let i): return "i:\(i)"
        case .number(let d):
            // Normalize -0.0 and IEEE-754 representation deterministically
            let norm = d == 0 ? 0.0 : d
            return "d:\(String(format: "%.9g", norm))"
        case .boolean(let b): return "b:\(b ? "1" : "0")"
        case .null: return "null"
        }
    }
}

public struct ConfigOptionSnapshot: Codable, Sendable, Equatable {
    public let groupName: String
    public let name: String
    public let type: String?
    public let value: ConfigSettingValue
    public let index: Int64?

    enum CodingKeys: String, CodingKey {
        case groupName = "group_name"
        case name
        case type
        case value
        case index
    }
}

public struct CyberpunkGraphicsSummary: Codable, Sendable, Equatable {
    public let settingsVersion: Int64?
    public let resolution: String?
    public let windowMode: String?
    public let vsync: String?
    public let maximumFPSOnOff: Bool?
    public let maximumFPSValue: Int64?
    public let quickPresets: String?
    public let resolutionScaling: String?
    public let fsr2: String?
    public let fsr3: String?
    public let metalfx: String?
    public let fsr3FrameGeneration: Bool?
    public let frameGeneration: String?
    public let dynamicResolutionScaling: Bool?
    public let drsTargetFPS: Int64?
    public let drsMinResolution: Int64?
    public let drsMaxResolution: Int64?
    public let textureQuality: String?
    public let rayTracing: Bool?
    public let rayTracedReflections: Bool?
    public let rayTracedSunShadows: Bool?
    public let rayTracedLocalShadows: Bool?
    public let rayTracedLighting: String?
    public let rayTracedPathTracing: Bool?
    public let crowdDensity: String?
    public let fieldOfView: Double?
    public let globalIlluminationRange: String?
    public let anisotropy: Int64?
    public let screenSpaceReflectionsQuality: String?
    public let ambientOcclusion: String?
    public let lodPreset: String?

    enum CodingKeys: String, CodingKey {
        case settingsVersion = "settings_version"
        case resolution
        case windowMode = "window_mode"
        case vsync
        case maximumFPSOnOff = "maximum_fps_on_off"
        case maximumFPSValue = "maximum_fps_value"
        case quickPresets = "quick_presets"
        case resolutionScaling = "resolution_scaling"
        case fsr2
        case fsr3
        case metalfx
        case fsr3FrameGeneration = "fsr3_frame_generation"
        case frameGeneration = "frame_generation"
        case dynamicResolutionScaling = "dynamic_resolution_scaling"
        case drsTargetFPS = "drs_target_fps"
        case drsMinResolution = "drs_min_resolution"
        case drsMaxResolution = "drs_max_resolution"
        case textureQuality = "texture_quality"
        case rayTracing = "ray_tracing"
        case rayTracedReflections = "ray_traced_reflections"
        case rayTracedSunShadows = "ray_traced_sun_shadows"
        case rayTracedLocalShadows = "ray_traced_local_shadows"
        case rayTracedLighting = "ray_traced_lighting"
        case rayTracedPathTracing = "ray_traced_path_tracing"
        case crowdDensity = "crowd_density"
        case fieldOfView = "field_of_view"
        case globalIlluminationRange = "global_illumination_range"
        case anisotropy
        case screenSpaceReflectionsQuality = "screen_space_reflections_quality"
        case ambientOcclusion = "ambient_occlusion"
        case lodPreset = "lod_preset"
    }
}

public struct ConfigOptionDiff: Codable, Sendable, Equatable {
    public let groupName: String
    public let optionName: String
    public let baselineValue: String?
    public let candidateValue: String?

    enum CodingKeys: String, CodingKey {
        case groupName = "group_name"
        case optionName = "option_name"
        case baselineValue = "baseline_value"
        case candidateValue = "candidate_value"
    }
}

public struct CyberpunkConfigSnapshot: Codable, Sendable, Equatable {
    public let sourcePath: String
    public let capturedAtISO8601: String
    public let settingsVersion: Int64?
    public let rawFileSHA256: String
    public let canonicalSettingsSHA256: String
    public let fullCanonicalSHA256: String
    public let fileSizeBytes: Int64
    public let summary: CyberpunkGraphicsSummary
    /// Canonical rendering, display, performance, and any unrecognized groups sorted by group name and option name.
    public let renderingGroups: [String: [ConfigOptionSnapshot]]

    enum CodingKeys: String, CodingKey {
        case sourcePath = "source_path"
        case capturedAtISO8601 = "captured_at_iso8601"
        case settingsVersion = "settings_version"
        case rawFileSHA256 = "raw_file_sha256"
        case canonicalSettingsSHA256 = "canonical_settings_sha256"
        case fullCanonicalSHA256 = "full_canonical_sha256"
        case fileSizeBytes = "file_size_bytes"
        case summary
        case renderingGroups = "rendering_groups"
    }

    public static let cyberpunkUserSettingsRelativePath =
        "Library/Containers/com.cdprojektred.cyberpunk/Data/Library/Application Support/CD Projekt Red/Cyberpunk 2077/UserSettings.json"

    public static func defaultCyberpunkUserSettingsURL(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        homeDirectory.appendingPathComponent(cyberpunkUserSettingsRelativePath, isDirectory: false)
    }

    public static let trackedRenderingGroups: Set<String> = [
        "/video/display",
        "/graphics/presets",
        "/graphics/raytracing",
        "/graphics/advanced",
        "/graphics/basic",
        "/graphics/performance",
        "/gameplay/performance",
        "/brightness"
    ]

    public static let nonRenderingExcludedGroups: Set<String> = [
        "/controls",
        "/controls/fppcameramouse",
        "/controls/tppcameramouse",
        "/controls/fppcamerapad",
        "/controls/tppcamerapad",
        "/controls/vehicle",
        "/controls/controller",
        "/audio/volume",
        "/audio/dynamicrange",
        "/audio/misc",
        "/language",
        "/accessibility",
        "/accessibility/interface",
        "/accessibility/difficulty",
        "/accessibility/subtitles",
        "/accessibility/controls",
        "/interface",
        "/interface/hud",
        "/interface/hudSafezones",
        "/gallery/favorites",
        "/ui_to_remove",
        "/gameplay/difficulty",
        "/gameplay/misc",
        "/gameplay/radioport",
        "/gameplay/dlcContent",
        "/gameplay/hud",
        "/gameplay/muteholocalls",
        "/key_bindings/SettingsLocomotion",
        "/key_bindings/SettingsGeneral",
        "/key_bindings/SettingsBraindance",
        "/key_bindings/SettingsUI",
        "/key_bindings/SettingsVehicle"
    ]

    public static func capture(fromPath path: String = defaultCyberpunkUserSettingsURL().path) throws -> CyberpunkConfigSnapshot {
        let (text, meta) = try FileStabilityChecker.readStableUTF8(atPath: path, maxBytes: 8 * 1024 * 1024)
        let rawHash = sha256Hex(Data(text.utf8))
        let now = ISO8601DateFormatter().string(from: Date())
        return try parse(
            text: text,
            sourcePath: path,
            rawFileSHA256: rawHash,
            fileSizeBytes: meta.sizeBytes,
            capturedAtISO8601: now
        )
    }

    public static func parse(
        text: String,
        sourcePath: String = "in-memory",
        rawFileSHA256: String? = nil,
        fileSizeBytes: Int64? = nil,
        capturedAtISO8601: String = ISO8601DateFormatter().string(from: Date())
    ) throws -> CyberpunkConfigSnapshot {
        let rootVal = try StrictJSONParser.parse(text)
        guard case .object(let rootObj) = rootVal else {
            throw OverdriveError.malformedBenchmark("UserSettings.json root must be a JSON object")
        }

        let settingsVersion: Int64?
        if case .integer(let v) = rootObj["version"] {
            settingsVersion = v
        } else {
            settingsVersion = nil
        }

        guard case .array(let groupArray) = rootObj["data"] else {
            throw OverdriveError.malformedBenchmark("UserSettings.json missing 'data' array")
        }

        var allGroups: [String: [ConfigOptionSnapshot]] = [:]
        var renderingGroups: [String: [ConfigOptionSnapshot]] = [:]

        for groupVal in groupArray {
            guard case .object(let groupObj) = groupVal,
                  case .string(let groupName) = groupObj["group_name"],
                  case .array(let optionArray) = groupObj["options"] else {
                throw OverdriveError.malformedBenchmark("Malformed group entry in UserSettings.json 'data'")
            }

            var parsedOptions: [ConfigOptionSnapshot] = []
            parsedOptions.reserveCapacity(optionArray.count)

            for optVal in optionArray {
                guard case .object(let optObj) = optVal,
                      case .string(let optName) = optObj["name"] else {
                    throw OverdriveError.malformedBenchmark("Malformed option entry in group '\(groupName)'")
                }

                let optType: String?
                if case .string(let t) = optObj["type"] {
                    optType = t
                } else {
                    optType = nil
                }

                let optIndex: Int64?
                if case .integer(let idx) = optObj["index"] {
                    optIndex = idx
                } else {
                    optIndex = nil
                }

                let parsedValue: ConfigSettingValue
                if let rawVal = optObj["value"] {
                    parsedValue = try convertScalar(rawVal, context: "\(groupName)::\(optName)")
                } else {
                    parsedValue = .null
                }

                parsedOptions.append(ConfigOptionSnapshot(
                    groupName: groupName,
                    name: optName,
                    type: optType,
                    value: parsedValue,
                    index: optIndex
                ))
            }

            let sortedOptions = parsedOptions.sorted { $0.name < $1.name }
            allGroups[groupName] = sortedOptions

            let includeInRendering = trackedRenderingGroups.contains(groupName) || !nonRenderingExcludedGroups.contains(groupName)
            if includeInRendering {
                renderingGroups[groupName] = sortedOptions
            }
        }

        let canonicalRenderingHash = sha256Hex(Data(canonicalRepresentation(version: settingsVersion, groups: renderingGroups).utf8))
        let fullCanonicalHash = sha256Hex(Data(canonicalRepresentation(version: settingsVersion, groups: allGroups).utf8))
        let rawHash = rawFileSHA256 ?? sha256Hex(Data(text.utf8))
        let byteCount = fileSizeBytes ?? Int64(text.utf8.count)

        let summary = buildSummary(version: settingsVersion, groups: renderingGroups)

        return CyberpunkConfigSnapshot(
            sourcePath: sourcePath,
            capturedAtISO8601: capturedAtISO8601,
            settingsVersion: settingsVersion,
            rawFileSHA256: rawHash,
            canonicalSettingsSHA256: canonicalRenderingHash,
            fullCanonicalSHA256: fullCanonicalHash,
            fileSizeBytes: byteCount,
            summary: summary,
            renderingGroups: renderingGroups
        )
    }

    public static func diff(from baseline: CyberpunkConfigSnapshot, to candidate: CyberpunkConfigSnapshot) -> [ConfigOptionDiff] {
        var diffs: [ConfigOptionDiff] = []
        let allGroupNames = Set(baseline.renderingGroups.keys).union(candidate.renderingGroups.keys).sorted()
        for group in allGroupNames {
            let bMap = Dictionary(uniqueKeysWithValues: (baseline.renderingGroups[group] ?? []).map { ($0.name, $0) })
            let cMap = Dictionary(uniqueKeysWithValues: (candidate.renderingGroups[group] ?? []).map { ($0.name, $0) })
            let allOptionNames = Set(bMap.keys).union(cMap.keys).sorted()
            for optName in allOptionNames {
                let bOpt = bMap[optName]
                let cOpt = cMap[optName]
                if bOpt?.value.canonicalToken != cOpt?.value.canonicalToken || bOpt?.index != cOpt?.index {
                    diffs.append(ConfigOptionDiff(
                        groupName: group,
                        optionName: optName,
                        baselineValue: bOpt?.value.displayString,
                        candidateValue: cOpt?.value.displayString
                    ))
                }
            }
        }
        return diffs
    }

    private static func convertScalar(_ value: StrictJSONValue, context: String) throws -> ConfigSettingValue {
        switch value {
        case .string(let s): return .string(s)
        case .integer(let i): return .integer(i)
        case .number(let d): return .number(d)
        case .boolean(let b): return .boolean(b)
        case .null: return .null
        case .array, .object:
            throw OverdriveError.malformedBenchmark("Unexpected composite option value for '\(context)'")
        }
    }

    private static func canonicalRepresentation(version: Int64?, groups: [String: [ConfigOptionSnapshot]]) -> String {
        var lines: [String] = ["v:\(version.map(String.init) ?? "nil")"]
        for groupName in groups.keys.sorted() {
            let opts = (groups[groupName] ?? []).sorted { $0.name < $1.name }
            lines.append("G[\(groupName)]")
            for o in opts {
                let idx = o.index.map(String.init) ?? "nil"
                let ty = o.type ?? "nil"
                lines.append("  \(o.name)|\(ty)|\(o.value.canonicalToken)|idx=\(idx)")
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func buildSummary(version: Int64?, groups: [String: [ConfigOptionSnapshot]]) -> CyberpunkGraphicsSummary {
        func option(_ group: String, _ name: String) -> ConfigOptionSnapshot? {
            groups[group]?.first { $0.name == name }
        }
        func str(_ group: String, _ name: String) -> String? {
            guard let v = option(group, name)?.value else { return nil }
            if case .string(let s) = v { return s }
            return nil
        }
        func boolVal(_ group: String, _ name: String) -> Bool? {
            guard let v = option(group, name)?.value else { return nil }
            if case .boolean(let b) = v { return b }
            return nil
        }
        func intVal(_ group: String, _ name: String) -> Int64? {
            guard let v = option(group, name)?.value else { return nil }
            if case .integer(let i) = v { return i }
            return nil
        }
        func doubleVal(_ group: String, _ name: String) -> Double? {
            guard let v = option(group, name)?.value else { return nil }
            switch v {
            case .number(let d): return d
            case .integer(let i): return Double(i)
            default: return nil
            }
        }

        let crowd = str("/gameplay/performance", "CrowdDensity") ?? str("/graphics/performance", "CrowdDensity")

        return CyberpunkGraphicsSummary(
            settingsVersion: version,
            resolution: str("/video/display", "Resolution"),
            windowMode: str("/video/display", "WindowMode"),
            vsync: str("/video/display", "VSync"),
            maximumFPSOnOff: boolVal("/video/display", "MaximumFPS_OnOff"),
            maximumFPSValue: intVal("/video/display", "MaximumFPS_Value"),
            quickPresets: str("/graphics/presets", "QuickPresets"),
            resolutionScaling: str("/graphics/presets", "ResolutionScaling"),
            fsr2: str("/graphics/presets", "FSR2"),
            fsr3: str("/graphics/presets", "FSR3"),
            metalfx: str("/graphics/presets", "MetalFX"),
            fsr3FrameGeneration: boolVal("/graphics/presets", "FSR3_FrameGeneration"),
            frameGeneration: str("/graphics/presets", "FrameGeneration"),
            dynamicResolutionScaling: boolVal("/graphics/presets", "DynamicResolutionScaling"),
            drsTargetFPS: intVal("/graphics/presets", "DRS_TargetFPS"),
            drsMinResolution: intVal("/graphics/presets", "DRS_MinResolution"),
            drsMaxResolution: intVal("/graphics/presets", "DRS_MaxResolution"),
            textureQuality: str("/graphics/presets", "TextureQuality"),
            rayTracing: boolVal("/graphics/raytracing", "RayTracing"),
            rayTracedReflections: boolVal("/graphics/raytracing", "RayTracedReflections"),
            rayTracedSunShadows: boolVal("/graphics/raytracing", "RayTracedSunShadows"),
            rayTracedLocalShadows: boolVal("/graphics/raytracing", "RayTracedLocalShadows"),
            rayTracedLighting: str("/graphics/raytracing", "RayTracedLighting"),
            rayTracedPathTracing: boolVal("/graphics/raytracing", "RayTracedPathTracing"),
            crowdDensity: crowd,
            fieldOfView: doubleVal("/graphics/basic", "FieldOfView"),
            globalIlluminationRange: str("/graphics/advanced", "GlobaIlluminationRange"),
            anisotropy: intVal("/graphics/advanced", "Anisotropy"),
            screenSpaceReflectionsQuality: str("/graphics/advanced", "ScreenSpaceReflectionsQuality"),
            ambientOcclusion: str("/graphics/advanced", "AmbientOcclusion"),
            lodPreset: str("/graphics/advanced", "LODPreset")
        )
    }

    public static func sha256Hex(_ data: Data) -> String {
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        data.withUnsafeBytes { ptr in
            if let base = ptr.baseAddress {
                _ = CC_SHA256(base, CC_LONG(data.count), &digest)
            } else {
                _ = CC_SHA256(nil, 0, &digest)
            }
        }
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
