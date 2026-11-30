import Foundation
import OverdriveCore
import OverdriveGames
import OverdriveNativeBridge
import OverdriveTelemetry

public enum ReadinessSeverity: String, Codable, Sendable, Equatable, Comparable {
    case nominal = "nominal"
    case advisory = "advisory"
    case warning = "warning"
    case urgent = "urgent"

    private var rank: Int {
        switch self {
        case .nominal: return 0
        case .advisory: return 1
        case .warning: return 2
        case .urgent: return 3
        }
    }

    public static func < (lhs: ReadinessSeverity, rhs: ReadinessSeverity) -> Bool {
        lhs.rank < rhs.rank
    }
}

public enum ReadinessCategory: String, Codable, Sendable, Equatable {
    case power = "power"
    case thermal = "thermal"
    case memory = "memory"
    case backgroundCPU = "background_cpu"
    case gameIdentity = "game_identity"
    case capabilities = "capabilities"
    case configuration = "configuration"
}

public struct ReadinessFinding: Codable, Sendable, Equatable, Identifiable {
    public var id: String { findingId }
    public let findingId: String
    public let category: ReadinessCategory
    public let severity: ReadinessSeverity
    public let headline: String
    public let detail: String
    public let advisoryNote: String?

    public init(
        findingId: String,
        category: ReadinessCategory,
        severity: ReadinessSeverity,
        headline: String,
        detail: String,
        advisoryNote: String? = nil
    ) {
        self.findingId = findingId
        self.category = category
        self.severity = severity
        self.headline = headline
        self.detail = detail
        self.advisoryNote = advisoryNote
    }
}

public struct ProcessCPUResourceItem: Codable, Sendable, Equatable {
    public let pid: Int32
    public let name: String
    public let cpuPercentTotalCapacity: Double
    public let physFootprintBytes: UInt64?

    public init(pid: Int32, name: String, cpuPercentTotalCapacity: Double, physFootprintBytes: UInt64?) {
        self.pid = pid
        self.name = name
        self.cpuPercentTotalCapacity = cpuPercentTotalCapacity
        self.physFootprintBytes = physFootprintBytes
    }
}

public struct BackgroundResourceSummary: Codable, Sendable, Equatable {
    public let logicalCPUs: Int32
    public let systemTotalCPUPercent: Double
    public let selectedGameCPUPercent: Double
    public let associatedProcessesCPUPercent: Double
    public let overdriveSelfCPUPercent: Double
    public let unrelatedAppsCPUPercent: Double
    public let systemRemainderCPUPercent: Double
    public let topUnrelatedApps: [ProcessCPUResourceItem]
    public let sustainedSampleCount: Int
    public let observationNote: String

    public init(
        logicalCPUs: Int32,
        systemTotalCPUPercent: Double,
        selectedGameCPUPercent: Double,
        associatedProcessesCPUPercent: Double,
        overdriveSelfCPUPercent: Double,
        unrelatedAppsCPUPercent: Double,
        systemRemainderCPUPercent: Double,
        topUnrelatedApps: [ProcessCPUResourceItem],
        sustainedSampleCount: Int,
        observationNote: String
    ) {
        self.logicalCPUs = logicalCPUs
        self.systemTotalCPUPercent = systemTotalCPUPercent
        self.selectedGameCPUPercent = selectedGameCPUPercent
        self.associatedProcessesCPUPercent = associatedProcessesCPUPercent
        self.overdriveSelfCPUPercent = overdriveSelfCPUPercent
        self.unrelatedAppsCPUPercent = unrelatedAppsCPUPercent
        self.systemRemainderCPUPercent = systemRemainderCPUPercent
        self.topUnrelatedApps = topUnrelatedApps
        self.sustainedSampleCount = sustainedSampleCount
        self.observationNote = observationNote
    }
}

public struct PowerSourceStatus: Codable, Sendable, Equatable {
    public let valid: Bool
    public let acAttached: Bool
    public let hasBattery: Bool
    public let isCharging: Bool
    public let batteryPercent: Int?
    public let sourceType: String

    public init(
        valid: Bool,
        acAttached: Bool,
        hasBattery: Bool,
        isCharging: Bool,
        batteryPercent: Int?,
        sourceType: String
    ) {
        self.valid = valid
        self.acAttached = acAttached
        self.hasBattery = hasBattery
        self.isCharging = isCharging
        self.batteryPercent = batteryPercent
        self.sourceType = sourceType
    }
}

public struct SessionReadinessAssessment: Codable, Sendable, Equatable {
    public let assessedAtUTC: String
    public let overallSeverity: ReadinessSeverity
    public let overallHeadline: String
    public let powerSource: PowerSourceStatus
    public let lowPowerModeEnabled: Bool
    public let thermalState: String
    public let memoryPressureLevel: String
    public let swapUsedBytes: UInt64
    public let powerMonitoringValidatedOnHost: Bool
    public let findings: [ReadinessFinding]
    public let backgroundResources: BackgroundResourceSummary?
}

public protocol ReadinessEnvironmentReader: Sendable {
    func readPowerSourceStatus() -> PowerSourceStatus
    func readHostProfile() -> HostHardwareProfile
    func readCapabilities(experimentalPowerEnabled: Bool) -> [CapabilityDescriptor]
    func readAllProcessSnapshot() -> (timestampNs: UInt64, processes: [(pid: Int32, name: String, cpuTotalNs: UInt64, physFootprint: UInt64?)])
}

public struct MacOSReadinessEnvironmentReader: ReadinessEnvironmentReader {
    public init() {}

    public func readPowerSourceStatus() -> PowerSourceStatus {
        var raw = od_power_source_t()
        let rc = od_read_power_source_info(&raw)
        let typeStr = withUnsafeBytes(of: raw.power_source_type) { buf -> String in
            let bytes = buf.bindMemory(to: UInt8.self)
            let len = bytes.firstIndex(of: 0) ?? bytes.count
            return String(decoding: bytes[..<len], as: UTF8.self)
        }
        return PowerSourceStatus(
            valid: rc == 0 && raw.valid,
            acAttached: raw.ac_attached,
            hasBattery: raw.has_battery,
            isCharging: raw.is_charging,
            batteryPercent: raw.battery_capacity_pct >= 0 ? Int(raw.battery_capacity_pct) : nil,
            sourceType: typeStr.isEmpty ? "unknown" : typeStr
        )
    }

    public func readHostProfile() -> HostHardwareProfile {
        CapabilityRegistry.detectHostProfile()
    }

    public func readCapabilities(experimentalPowerEnabled: Bool) -> [CapabilityDescriptor] {
        CapabilityRegistry.evaluateCapabilities(experimentalPowerEnabled: experimentalPowerEnabled)
    }

    public func readAllProcessSnapshot() -> (timestampNs: UInt64, processes: [(pid: Int32, name: String, cpuTotalNs: UInt64, physFootprint: UInt64?)]) {
        let nowNs = OverdriveClock.monotonicNanoseconds()
        var pids = [Int32](repeating: 0, count: 4096)
        var count: Int32 = 0
        guard pids.withUnsafeMutableBufferPointer({ buf in
            od_list_all_pids(buf.baseAddress, Int32(buf.count), &count)
        }) == 0 else {
            return (nowNs, [])
        }
        var out: [(pid: Int32, name: String, cpuTotalNs: UInt64, physFootprint: UInt64?)] = []
        let limit = min(Int(count), pids.count)
        for i in 0..<limit {
            let pid = pids[i]
            if pid <= 0 { continue }
            var m = od_proc_metrics_t()
            if od_read_process_metrics(pid, &m) == 0 && m.rusage_status == OD_SUBQUERY_VALID {
                var pathBuf = [UInt8](repeating: 0, count: Int(MAXPATHLEN))
                let pathOK = pathBuf.withUnsafeMutableBufferPointer { ptr in
                    ptr.baseAddress!.withMemoryRebound(to: CChar.self, capacity: ptr.count) { cPtr in
                        od_read_process_path(pid, cPtr, ptr.count) == 0
                    }
                }
                let name: String
                if pathOK {
                    let len = pathBuf.firstIndex(of: 0) ?? pathBuf.count
                    name = URL(fileURLWithPath: String(decoding: pathBuf[..<len], as: UTF8.self)).lastPathComponent
                } else {
                    name = "pid_\(pid)"
                }
                let totalNs = m.user_time_ns &+ m.system_time_ns
                out.append((pid, name, totalNs, m.phys_footprint_bytes))
            }
        }
        return (nowNs, out)
    }
}

/// Deterministic, read-only Session Readiness & Background Resource Analyzer.
/// Never invents numerical scores, never fabricates FPS promises, never closes apps or purges RAM.
public actor SessionReadinessEngine {
    private let reader: ReadinessEnvironmentReader
    private var prevProcessSample: (timestampNs: UInt64, byPid: [Int32: (name: String, cpuNs: UInt64, footprint: UInt64?)])?
    private var recentBackgroundHistory: [BackgroundResourceSummary] = []

    public init(reader: ReadinessEnvironmentReader = MacOSReadinessEnvironmentReader()) {
        self.reader = reader
    }

    public func assess(
        telemetry: TelemetrySnapshot?,
        selectedGame: UniversalGameIdentity?,
        experimentalPowerEnabled: Bool,
        adapterConfigValid: Bool? = nil,
        adapterConfigNote: String? = nil
    ) -> SessionReadinessAssessment {
        let host = reader.readHostProfile()
        let powerSource = reader.readPowerSourceStatus()
        let caps = reader.readCapabilities(experimentalPowerEnabled: experimentalPowerEnabled)

        let thermalState = metricString(telemetry, key: "thermal.state") ?? mapFallbackThermal()
        let lowPowerMode = metricBool(telemetry, key: "power.low_power_mode") ?? ProcessInfo.processInfo.isLowPowerModeEnabled
        let memPressure = metricString(telemetry, key: "memory.pressure.level") ?? "unknown"
        let swapUsed = UInt64(metricDouble(telemetry, key: "memory.swap.used") ?? 0)
        let sysCPUPct = metricDouble(telemetry, key: "cpu.utilization.system")

        let bgSummary = computeBackgroundSummary(
            systemTotalCPUPercent: sysCPUPct,
            logicalCPUs: max(1, host.logicalCPUs),
            selectedGame: selectedGame
        )

        var findings: [ReadinessFinding] = []

        // 1. Thermal Advisory (§13)
        switch thermalState {
        case "nominal":
            break
        case "fair":
            findings.append(ReadinessFinding(
                findingId: "thermal.fair",
                category: .thermal,
                severity: .advisory,
                headline: "Your Mac is under mild thermal elevation (fair).",
                detail: "macOS reports thermal state 'fair'. Sustained load may transition toward throttling if cooling headroom is limited.",
                advisoryNote: "Informational advisory only; temperatures and fan RPM are not inferred."
            ))
        case "serious":
            findings.append(ReadinessFinding(
                findingId: "thermal.serious",
                category: .thermal,
                severity: .warning,
                headline: "Your Mac is under elevated thermal pressure.",
                detail: "macOS reports thermal state 'serious'. Frame pacing variance and clock reduction are likely under heavy GPU/CPU load.",
                advisoryNote: "Consider allowing your Mac to cool or lowering workload demand."
            ))
        case "critical":
            findings.append(ReadinessFinding(
                findingId: "thermal.critical",
                category: .thermal,
                severity: .urgent,
                headline: "Urgent thermal pressure: reduce or stop workload.",
                detail: "macOS reports thermal state 'critical'.",
                advisoryNote: "Reduce workload or stop gaming until thermal pressure returns toward nominal."
            ))
        default:
            findings.append(ReadinessFinding(
                findingId: "thermal.unknown",
                category: .thermal,
                severity: .advisory,
                headline: "Thermal state is unavailable.",
                detail: "Observed thermal.state = '\(thermalState)'."
            ))
        }

        // 2. Power & Low Power Mode
        if lowPowerMode {
            findings.append(ReadinessFinding(
                findingId: "power.low_power_mode",
                category: .power,
                severity: .warning,
                headline: "Low Power Mode is enabled.",
                detail: "macOS Low Power Mode actively restricts performance budgets.",
                advisoryNote: "Disable Low Power Mode in System Settings if maximum sustained performance is desired."
            ))
        }
        if powerSource.valid && powerSource.hasBattery && !powerSource.acAttached {
            findings.append(ReadinessFinding(
                findingId: "power.on_battery",
                category: .power,
                severity: .advisory,
                headline: "Running on battery power.",
                detail: "No external AC adapter is currently providing power (\(powerSource.batteryPercent.map { "\($0)%" } ?? "battery")).",
                advisoryNote: "Connect external AC power for consistent multi-run comparisons."
            ))
        }

        // 3. Memory Pressure & Swap (§11, §12 — never free-RAM threshold!)
        if memPressure == "critical" {
            findings.append(ReadinessFinding(
                findingId: "memory.pressure_critical",
                category: .memory,
                severity: .warning,
                headline: "Memory pressure is critical.",
                detail: "macOS reports critical unified memory pressure with \(formatGiB(swapUsed)) GiB swap used.",
                advisoryNote: "Critical memory pressure can cause paging stalls. OVERDRIVE will never purge RAM automatically."
            ))
        } else if memPressure == "warn" {
            findings.append(ReadinessFinding(
                findingId: "memory.pressure_warn",
                category: .memory,
                severity: .advisory,
                headline: "Memory pressure is elevated.",
                detail: "macOS reports 'warn' memory pressure (\(formatGiB(swapUsed)) GiB swap used).",
                advisoryNote: "In E3-02/E3-03 testing on 16 GB Apple Silicon, 'warn' pressure occurred routinely without automatic FPS loss; 'critical' pressure warrants attention."
            ))
        }

        // 4. Sustained Background CPU Contention (§12 — normalized whole-system % across sustained samples)
        if let bg = bgSummary {
            let sustainedThresholdPct = 20.0
            let sustainedCount = recentBackgroundHistory.filter { $0.unrelatedAppsCPUPercent >= sustainedThresholdPct }.count
            if bg.unrelatedAppsCPUPercent >= sustainedThresholdPct && sustainedCount >= 2 {
                let topDesc = bg.topUnrelatedApps.prefix(3).map { "\($0.name) (\(String(format: "%.1f", $0.cpuPercentTotalCapacity))%)" }.joined(separator: ", ")
                findings.append(ReadinessFinding(
                    findingId: "background_cpu.substantial",
                    category: .backgroundCPU,
                    severity: .warning,
                    headline: "Background applications are using substantial CPU resources.",
                    detail: "Unrelated applications average \(String(format: "%.1f", bg.unrelatedAppsCPUPercent))% of total CPU capacity (\(topDesc)).",
                    advisoryNote: "Review heavy background tasks manually if tail frame-time spikes occur; OVERDRIVE does not terminate apps automatically."
                ))
            }
        }

        // 5. Game Attribution & Capabilities (§11, §16)
        if let game = selectedGame {
            if game.runningStatus == .identityUncertain {
                findings.append(ReadinessFinding(
                    findingId: "game.identity_uncertain",
                    category: .gameIdentity,
                    severity: .advisory,
                    headline: "Game process attribution requires confirmation.",
                    detail: game.attributionNote,
                    advisoryNote: "Confirm or select the target process manually in Games."
                ))
            }
            if !game.adapterAvailable {
                findings.append(ReadinessFinding(
                    findingId: "capabilities.universal_only",
                    category: .capabilities,
                    severity: .advisory,
                    headline: "Some game-specific features are unavailable.",
                    detail: "No verified optimization adapter exists for \(game.displayName) (\(game.runtimeClassification.rawValue)).",
                    advisoryNote: "Universal CPU, memory pressure, thermal monitoring, Session Readiness, and session logging remain active."
                ))
            }
        }

        let powerValidated = (host.modelIdentifier == "Mac17,2" && host.machineArch == "arm64" && host.osBuild == "25G332")
        if experimentalPowerEnabled && !powerValidated {
            findings.append(ReadinessFinding(
                findingId: "power.unvalidated_environment",
                category: .capabilities,
                severity: .advisory,
                headline: "Power monitoring is not validated on this environment.",
                detail: "IOReport Energy Model power was cross-validated only on Mac17,2 / macOS build 25G332; running on \(host.modelIdentifier) build \(host.osBuild)."
            ))
        } else if !caps.filter({ !$0.availableOnHost && $0.id != "power.ioreport_experimental" }).isEmpty {
            findings.append(ReadinessFinding(
                findingId: "capabilities.partial",
                category: .capabilities,
                severity: .advisory,
                headline: "Some telemetry providers reported limited availability.",
                detail: caps.filter { !$0.availableOnHost && $0.id != "power.ioreport_experimental" }.map(\.id).joined(separator: ", ")
            ))
        }

        if let cfgValid = adapterConfigValid, !cfgValid {
            findings.append(ReadinessFinding(
                findingId: "config.validation_issue",
                category: .configuration,
                severity: .warning,
                headline: "Game configuration inspection flagged an issue.",
                detail: adapterConfigNote ?? "Configuration schema or integrity check failed."
            ))
        }

        let maxSev = findings.map(\.severity).max() ?? .nominal
        let overallHeadline: String
        switch maxSev {
        case .nominal:
            overallHeadline = "Ready to play."
        case .advisory:
            overallHeadline = findings.first?.headline ?? "Ready with informational advisories."
        case .warning:
            overallHeadline = findings.first(where: { $0.severity == .warning })?.headline ?? "Attention recommended before sustained play."
        case .urgent:
            overallHeadline = findings.first(where: { $0.severity == .urgent })?.headline ?? "Urgent thermal warning."
        }

        return SessionReadinessAssessment(
            assessedAtUTC: OverdriveClock.wallClockISO8601(),
            overallSeverity: maxSev,
            overallHeadline: overallHeadline,
            powerSource: powerSource,
            lowPowerModeEnabled: lowPowerMode,
            thermalState: thermalState,
            memoryPressureLevel: memPressure,
            swapUsedBytes: swapUsed,
            powerMonitoringValidatedOnHost: powerValidated,
            findings: findings,
            backgroundResources: bgSummary
        )
    }

    private func computeBackgroundSummary(
        systemTotalCPUPercent: Double?,
        logicalCPUs: Int32,
        selectedGame: UniversalGameIdentity?
    ) -> BackgroundResourceSummary? {
        let snap = reader.readAllProcessSnapshot()
        var currentMap: [Int32: (name: String, cpuNs: UInt64, footprint: UInt64?)] = [:]
        for p in snap.processes {
            currentMap[p.pid] = (p.name, p.cpuTotalNs, p.physFootprint)
        }
        defer { prevProcessSample = (snap.timestampNs, currentMap) }

        guard let prev = prevProcessSample, snap.timestampNs > prev.timestampNs else {
            return nil
        }

        let dtNs = Double(snap.timestampNs - prev.timestampNs)
        let capacityNs = dtNs * Double(logicalCPUs)
        guard capacityNs > 0 else { return nil }

        let selfPid = getpid()
        let selectedPid = selectedGame?.processIdentity?.pid
        let assocPids = Set(selectedGame?.associatedProcessGroup.map(\.pid) ?? [])

        var selectedPct = 0.0
        var assocPct = 0.0
        var selfPct = 0.0
        var unrelatedPct = 0.0
        var unrelatedList: [ProcessCPUResourceItem] = []

        for (pid, curr) in currentMap {
            guard let old = prev.byPid[pid], curr.cpuNs >= old.cpuNs else { continue }
            let pct = (Double(curr.cpuNs - old.cpuNs) / capacityNs) * 100.0
            if pid == selfPid {
                selfPct += pct
            } else if pid == selectedPid {
                selectedPct += pct
            } else if assocPids.contains(pid) {
                assocPct += pct
            } else {
                unrelatedPct += pct
                if pct >= 0.5 {
                    unrelatedList.append(ProcessCPUResourceItem(
                        pid: pid,
                        name: curr.name,
                        cpuPercentTotalCapacity: pct,
                        physFootprintBytes: curr.footprint
                    ))
                }
            }
        }

        unrelatedList.sort { $0.cpuPercentTotalCapacity > $1.cpuPercentTotalCapacity }
        let sysTotal = systemTotalCPUPercent ?? (selectedPct + assocPct + selfPct + unrelatedPct)
        let remainder = max(0.0, sysTotal - (selectedPct + assocPct + selfPct + unrelatedPct))

        let summary = BackgroundResourceSummary(
            logicalCPUs: logicalCPUs,
            systemTotalCPUPercent: sysTotal,
            selectedGameCPUPercent: selectedPct,
            associatedProcessesCPUPercent: assocPct,
            overdriveSelfCPUPercent: selfPct,
            unrelatedAppsCPUPercent: unrelatedPct,
            systemRemainderCPUPercent: remainder,
            topUnrelatedApps: Array(unrelatedList.prefix(10)),
            sustainedSampleCount: recentBackgroundHistory.count + 1,
            observationNote: "All CPU percentages normalized to % of total \(logicalCPUs)-core capacity."
        )
        recentBackgroundHistory.append(summary)
        if recentBackgroundHistory.count > 5 {
            recentBackgroundHistory.removeFirst(recentBackgroundHistory.count - 5)
        }
        return summary
    }

    private func mapFallbackThermal() -> String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "nominal"
        case .fair: return "fair"
        case .serious: return "serious"
        case .critical: return "critical"
        @unknown default: return "unknown"
        }
    }

    private func metricString(_ snap: TelemetrySnapshot?, key: String) -> String? {
        guard let m = snap?.metrics.first(where: { $0.metric == key }),
              case .string(let s) = m.value else { return nil }
        return s
    }

    private func metricBool(_ snap: TelemetrySnapshot?, key: String) -> Bool? {
        guard let m = snap?.metrics.first(where: { $0.metric == key }),
              case .boolean(let b) = m.value else { return nil }
        return b
    }

    private func metricDouble(_ snap: TelemetrySnapshot?, key: String) -> Double? {
        guard let m = snap?.metrics.first(where: { $0.metric == key }) else { return nil }
        switch m.value {
        case .double(let n): return n
        case .integer(let i): return Double(i)
        default: return nil
        }
    }

    private func formatGiB(_ bytes: UInt64) -> String {
        String(format: "%.2f", Double(bytes) / 1_073_741_824.0)
    }
}
