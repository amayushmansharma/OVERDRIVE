import Foundation
import OverdriveNativeBridge

public enum InterfaceClassification: String, Codable, Sendable {
    case publicAPI = "public_api"
    case privateAPI = "private_api"
    case gameSpecific = "game_specific"
    case unsupported = "unsupported"
}

public struct CapabilityDescriptor: Codable, Sendable, Equatable {
    public let id: String
    public let provider: String
    public let availableOnHost: Bool
    public let enabledInSession: Bool
    public let interfaceType: InterfaceClassification
    public let privilegesRequired: String
    public let experimental: Bool
    public let validationScope: String
    public let unavailabilityReason: String?
    public let fallback: String?

    enum CodingKeys: String, CodingKey {
        case id
        case provider
        case availableOnHost = "available_on_host"
        case enabledInSession = "enabled_in_session"
        case interfaceType = "interface_type"
        case privilegesRequired = "privileges_required"
        case experimental
        case validationScope = "validation_scope"
        case unavailabilityReason = "unavailability_reason"
        case fallback
    }
}

public struct HostHardwareProfile: Codable, Sendable, Equatable {
    public let modelIdentifier: String
    public let machineArch: String
    public let logicalCPUs: Int32
    public let physicalCPUs: Int32
    public let physicalMemoryBytes: UInt64
    public let pageSizeBytes: UInt64
    public let osVersionString: String
    public let osBuild: String
    public let kernelRelease: String
    public let testedHardwareNote: String

    enum CodingKeys: String, CodingKey {
        case modelIdentifier = "model_identifier"
        case machineArch = "machine_arch"
        case logicalCPUs = "logical_cpus"
        case physicalCPUs = "physical_cpus"
        case physicalMemoryBytes = "physical_memory_bytes"
        case pageSizeBytes = "page_size_bytes"
        case osVersionString = "os_version"
        case osBuild = "os_build"
        case kernelRelease = "kernel_release"
        case testedHardwareNote = "tested_hardware_note"
    }
}

public enum CapabilityRegistry {
    public static func detectHostProfile() -> HostHardwareProfile {
        let model = sysctlString("hw.model") ?? "unknown"
        let arch = sysctlString("hw.machine") ?? "unknown"
        let logical = sysctlInt32("hw.logicalcpu") ?? Int32(ProcessInfo.processInfo.processorCount)
        let physical = sysctlInt32("hw.physicalcpu") ?? logical
        let mem = sysctlUInt64("hw.memsize") ?? ProcessInfo.processInfo.physicalMemory
        let pageSize = sysctlUInt64("hw.pagesize") ?? UInt64(getpagesize())
        let osBuild = sysctlString("kern.osversion") ?? "unknown"
        let kernel = sysctlString("kern.osrelease") ?? "unknown"
        let osVer = ProcessInfo.processInfo.operatingSystemVersionString

        let testedNote = (model == "Mac17,2" && arch == "arm64" && osBuild == "25G332")
            ? "Tested reference target (Mac17,2 / Apple M5, macOS build 25G332)"
            : "Untested hardware or OS build configuration (\(model), \(arch), build \(osBuild))"

        return HostHardwareProfile(
            modelIdentifier: model,
            machineArch: arch,
            logicalCPUs: logical,
            physicalCPUs: physical,
            physicalMemoryBytes: mem,
            pageSizeBytes: pageSize,
            osVersionString: osVer,
            osBuild: osBuild,
            kernelRelease: kernel,
            testedHardwareNote: testedNote
        )
    }

    /// Runtime capability probe. Note: Does NOT load private IOReport unless `experimentalPowerEnabled == true`.
    public static func evaluateCapabilities(
        experimentalPowerEnabled: Bool = false,
        experimentalPowerRuntimeAvailable: Bool? = nil
    ) -> [CapabilityDescriptor] {
        var caps: [CapabilityDescriptor] = []

        var cpuProbe = od_cpu_ticks_t()
        let cpuOK = od_read_system_cpu_ticks(&cpuProbe) == 0
        caps.append(CapabilityDescriptor(
            id: "cpu.utilization.system",
            provider: "mach.host_statistics64",
            availableOnHost: cpuOK,
            enabledInSession: cpuOK,
            interfaceType: .publicAPI,
            privilegesRequired: "none",
            experimental: false,
            validationScope: "Verified on Mac17,2 (M5) macOS 26.7.2",
            unavailabilityReason: cpuOK ? nil : "host_statistics64(HOST_CPU_LOAD_INFO) failed",
            fallback: nil
        ))

        var perCoreBuf = [od_cpu_ticks_t](repeating: od_cpu_ticks_t(), count: 128)
        var coreCount: UInt32 = 0
        let perCoreOK = perCoreBuf.withUnsafeMutableBufferPointer { buf in
            od_read_per_core_cpu_ticks(buf.baseAddress, UInt32(buf.count), &coreCount) == 0 && coreCount > 0
        }
        caps.append(CapabilityDescriptor(
            id: "cpu.utilization.per_core",
            provider: "mach.host_processor_info",
            availableOnHost: perCoreOK,
            enabledInSession: perCoreOK,
            interfaceType: .publicAPI,
            privilegesRequired: "none",
            experimental: false,
            validationScope: "Verified on Mac17,2 (10 cores); logical core IDs only",
            unavailabilityReason: perCoreOK ? nil : "host_processor_info failed",
            fallback: "cpu.utilization.system"
        ))

        var selfProc = od_proc_metrics_t()
        let procOK = od_read_process_metrics(getpid(), &selfProc) == 0 && selfProc.rusage_status == OD_SUBQUERY_VALID
        let procErr = selfProc.rusage_errno
        caps.append(CapabilityDescriptor(
            id: "process.telemetry",
            provider: "libproc.proc_pid_rusage",
            availableOnHost: procOK,
            enabledInSession: procOK,
            interfaceType: .publicAPI,
            privilegesRequired: "none (same-user PIDs only)",
            experimental: false,
            validationScope: "Verified for user-owned PIDs; EPERM on root daemons",
            unavailabilityReason: procOK ? nil : "proc_pid_rusage failed (errno=\(procErr))",
            fallback: nil
        ))

        var vmProbe = od_vm_stats_t()
        let vmOK = od_read_vm_stats(&vmProbe) == 0
        caps.append(CapabilityDescriptor(
            id: "memory.unified_vm",
            provider: "mach.host_statistics64",
            availableOnHost: vmOK,
            enabledInSession: vmOK,
            interfaceType: .publicAPI,
            privilegesRequired: "none",
            experimental: false,
            validationScope: "Verified with dynamic page size",
            unavailabilityReason: vmOK ? nil : "HOST_VM_INFO64 failed",
            fallback: nil
        ))

        var swapProbe = od_swap_usage_t()
        let swapOK = od_read_swap_usage(&swapProbe) == 0
        caps.append(CapabilityDescriptor(
            id: "memory.swap",
            provider: "sysctl.vm.swapusage",
            availableOnHost: swapOK,
            enabledInSession: swapOK,
            interfaceType: .publicAPI,
            privilegesRequired: "none",
            experimental: false,
            validationScope: "Verified on macOS 26.7.2",
            unavailabilityReason: swapOK ? nil : "vm.swapusage unavailable",
            fallback: nil
        ))

        var pressureLevel: Int32 = 0
        let pressureOK = od_read_memory_pressure_level(&pressureLevel) == 0
        caps.append(CapabilityDescriptor(
            id: "memory.pressure_level",
            provider: "sysctl.kern.memorystatus_vm_pressure_level",
            availableOnHost: pressureOK,
            enabledInSession: pressureOK,
            interfaceType: .publicAPI,
            privilegesRequired: "none",
            experimental: false,
            validationScope: "Verified categorical pressure level (1/2/4)",
            unavailabilityReason: pressureOK ? nil : "sysctl unavailable",
            fallback: nil
        ))

        caps.append(CapabilityDescriptor(
            id: "thermal.state",
            provider: "Foundation.ProcessInfo.thermalState",
            availableOnHost: true,
            enabledInSession: true,
            interfaceType: .publicAPI,
            privilegesRequired: "none",
            experimental: false,
            validationScope: "Verified public coarse 4-state thermal pressure",
            unavailabilityReason: nil,
            fallback: nil
        ))

        caps.append(CapabilityDescriptor(
            id: "games.detection",
            provider: "AppKit.NSWorkspace+libproc",
            availableOnHost: true,
            enabledInSession: true,
            interfaceType: .publicAPI,
            privilegesRequired: "none",
            experimental: false,
            validationScope: "Verified bundle + path + start_tvsec identity",
            unavailabilityReason: nil,
            fallback: nil
        ))

        caps.append(CapabilityDescriptor(
            id: "benchmark.cyberpunk2077",
            provider: "OverdriveBenchmark",
            availableOnHost: true,
            enabledInSession: true,
            interfaceType: .gameSpecific,
            privilegesRequired: "none (read-only)",
            experimental: false,
            validationScope: "Verified on Cyberpunk 2077 v2.31/2.3.3 schema",
            unavailabilityReason: nil,
            fallback: nil
        ))

        // Experimental private power provider (never loaded unless explicitly opted in)
        let powerAvailable = experimentalPowerEnabled ? (experimentalPowerRuntimeAvailable ?? false) : false
        caps.append(CapabilityDescriptor(
            id: "power.cpu_gpu.experimental",
            provider: "IOReport (private libIOReport.dylib)",
            availableOnHost: powerAvailable,
            enabledInSession: experimentalPowerEnabled && powerAvailable,
            interfaceType: .privateAPI,
            privilegesRequired: "none",
            experimental: true,
            validationScope: "Reference-cross-validated at idle on M5; unvalidated under gaming loads",
            unavailabilityReason: experimentalPowerEnabled ? (powerAvailable ? nil : "IOReport unavailable or failed initialization") : "disabled_by_default (use --experimental-power)",
            fallback: nil
        ))

        // Explicit exclusions (visible, never hidden)
        let excluded: [(String, String, String)] = [
            ("fps.live", "Excluded: A-09 Metal HUD logging was inconclusive; universal external hooking blocked by SIP", "benchmark.cyberpunk2077"),
            ("frame_times.live", "Excluded: Individual live frame times unavailable externally on macOS", "benchmark.cyberpunk2077"),
            ("temperature.cpu_gpu_celsius", "Excluded: IOHID PMU tdie* sensors lack verified CPU/GPU die mapping on M5", "thermal.state"),
            ("frequency.cpu_gpu_mhz", "Excluded: IOReport exposes voltage states only; requires undocumented DVFS table", "none"),
            ("fan.rpm", "Excluded: AppleSMC fan keys undocumented and absent from public IORegistry", "none"),
            ("config.write", "Excluded: Configuration modification deferred outside Phase 2 MVP scope", "none")
        ]
        for (id, reason, fb) in excluded {
            caps.append(CapabilityDescriptor(
                id: id,
                provider: "none",
                availableOnHost: false,
                enabledInSession: false,
                interfaceType: .unsupported,
                privilegesRequired: "N/A",
                experimental: false,
                validationScope: "Excluded by Milestone 0 / Phase 2 contract",
                unavailabilityReason: reason,
                fallback: fb == "none" ? nil : fb
            ))
        }

        return caps
    }

    private static func sysctlString(_ name: String) -> String? {
        var buf = [UInt8](repeating: 0, count: 256)
        let rc = buf.withUnsafeMutableBufferPointer { ptr in
            ptr.baseAddress!.withMemoryRebound(to: CChar.self, capacity: ptr.count) { cPtr in
                od_sysctl_string(name, cPtr, ptr.count)
            }
        }
        guard rc == 0 else { return nil }
        let len = buf.firstIndex(of: 0) ?? buf.count
        return String(decoding: buf[..<len], as: UTF8.self)
    }

    private static func sysctlInt32(_ name: String) -> Int32? {
        var val: Int32 = 0
        guard od_sysctl_int32(name, &val) == 0 else { return nil }
        return val
    }

    private static func sysctlUInt64(_ name: String) -> UInt64? {
        var val: UInt64 = 0
        guard od_sysctl_uint64(name, &val) == 0 else { return nil }
        return val
    }
}
