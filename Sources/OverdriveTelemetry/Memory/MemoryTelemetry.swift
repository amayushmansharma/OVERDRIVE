import Foundation
import OverdriveCore
import OverdriveNativeBridge

public struct RawVMStats: Sendable, Equatable {
    public let pageSize: UInt64
    public let freePages: UInt64
    public let activePages: UInt64
    public let inactivePages: UInt64
    public let wiredPages: UInt64
    public let compressorPages: UInt64
    public let purgeablePages: UInt64
    public let speculativePages: UInt64

    public init(
        pageSize: UInt64,
        freePages: UInt64,
        activePages: UInt64,
        inactivePages: UInt64,
        wiredPages: UInt64,
        compressorPages: UInt64,
        purgeablePages: UInt64,
        speculativePages: UInt64
    ) {
        self.pageSize = pageSize
        self.freePages = freePages
        self.activePages = activePages
        self.inactivePages = inactivePages
        self.wiredPages = wiredPages
        self.compressorPages = compressorPages
        self.purgeablePages = purgeablePages
        self.speculativePages = speculativePages
    }
}

public struct RawSwapUsage: Sendable, Equatable {
    public let totalBytes: UInt64
    public let usedBytes: UInt64
    public let freeBytes: UInt64
    public let encrypted: Bool

    public init(totalBytes: UInt64, usedBytes: UInt64, freeBytes: UInt64, encrypted: Bool) {
        self.totalBytes = totalBytes
        self.usedBytes = usedBytes
        self.freeBytes = freeBytes
        self.encrypted = encrypted
    }
}

public protocol MemoryTelemetrySource: Sendable {
    func readPhysicalMemoryBytes() -> UInt64
    func readVMStats() throws -> RawVMStats
    func readSwapUsage() throws -> RawSwapUsage
    func readMemoryPressureLevel() throws -> Int32
}

public struct MachMemoryTelemetrySource: MemoryTelemetrySource {
    public init() {}

    public func readPhysicalMemoryBytes() -> UInt64 {
        ProcessInfo.processInfo.physicalMemory
    }

    public func readVMStats() throws -> RawVMStats {
        var vm = od_vm_stats_t()
        let rc = od_read_vm_stats(&vm)
        guard rc == 0 else {
            throw OverdriveError.nativeAPIFailure(api: "host_statistics64(HOST_VM_INFO64)", code: rc, detail: "VM query failed")
        }
        return RawVMStats(
            pageSize: vm.page_size,
            freePages: vm.free_pages,
            activePages: vm.active_pages,
            inactivePages: vm.inactive_pages,
            wiredPages: vm.wired_pages,
            compressorPages: vm.compressor_pages,
            purgeablePages: vm.purgeable_pages,
            speculativePages: vm.speculative_pages
        )
    }

    public func readSwapUsage() throws -> RawSwapUsage {
        var swap = od_swap_usage_t()
        let rc = od_read_swap_usage(&swap)
        guard rc == 0 else {
            throw OverdriveError.nativeAPIFailure(api: "sysctl(vm.swapusage)", code: rc, detail: "Swap query failed")
        }
        return RawSwapUsage(
            totalBytes: swap.total_bytes,
            usedBytes: swap.used_bytes,
            freeBytes: swap.free_bytes,
            encrypted: swap.encrypted
        )
    }

    public func readMemoryPressureLevel() throws -> Int32 {
        var level: Int32 = 0
        let rc = od_read_memory_pressure_level(&level)
        guard rc == 0 else {
            throw OverdriveError.nativeAPIFailure(api: "sysctl(kern.memorystatus_vm_pressure_level)", code: rc, detail: "Pressure query failed")
        }
        return level
    }
}

public struct MemoryTelemetryProvider: Sendable {
    private let source: MemoryTelemetrySource

    public init(source: MemoryTelemetrySource = MachMemoryTelemetrySource()) {
        self.source = source
    }

    public static func mapPressureLevel(_ raw: Int32) -> String {
        switch raw {
        case 1: return "normal"
        case 2: return "warn"
        case 4: return "critical"
        default: return "unknown(\(raw))"
        }
    }

    public func sample(timestampNs: UInt64) -> [MetricSample] {
        var out: [MetricSample] = []
        let phys = source.readPhysicalMemoryBytes()
        out.append(MetricSample(
            metric: "memory.physical_total",
            value: .integer(Int64(clamping: phys)),
            unit: .bytes,
            availability: .available,
            source: "Foundation.ProcessInfo.physicalMemory",
            timestampMonotonicNs: timestampNs,
            validationStatus: .verifiedPublicAPI
        ))

        // Component VM stats (never double-count purgeable with active/inactive)
        do {
            let vm = try source.readVMStats()
            let components: [(String, UInt64)] = [
                ("memory.vm.free", vm.freePages),
                ("memory.vm.active", vm.activePages),
                ("memory.vm.inactive", vm.inactivePages),
                ("memory.vm.wired", vm.wiredPages),
                ("memory.vm.compressed", vm.compressorPages),
                ("memory.vm.purgeable_subset", vm.purgeablePages),
                ("memory.vm.speculative", vm.speculativePages)
            ]
            for (name, pages) in components {
                let bytes = try UnitConverter.pagesToBytes(pages: pages, pageSize: vm.pageSize)
                out.append(MetricSample(
                    metric: name,
                    value: .integer(Int64(clamping: bytes)),
                    unit: .bytes,
                    availability: .available,
                    source: "mach.host_statistics64(HOST_VM_INFO64)",
                    timestampMonotonicNs: timestampNs,
                    validationStatus: .verifiedPublicAPI
                ))
            }
        } catch let e as OverdriveError {
            out.append(MetricSample.unavailable(
                metric: "memory.vm",
                unit: .bytes,
                availability: .unavailable,
                source: "mach.host_statistics64(HOST_VM_INFO64)",
                timestampMonotonicNs: timestampNs,
                reason: e.description
            ))
        } catch {
            out.append(MetricSample.unavailable(
                metric: "memory.vm",
                unit: .bytes,
                availability: .unavailable,
                source: "mach.host_statistics64(HOST_VM_INFO64)",
                timestampMonotonicNs: timestampNs,
                reason: error.localizedDescription
            ))
        }

        // Swap usage
        do {
            let swap = try source.readSwapUsage()
            out.append(MetricSample(
                metric: "memory.swap.total",
                value: .integer(Int64(clamping: swap.totalBytes)),
                unit: .bytes,
                availability: .available,
                source: "sysctl.vm.swapusage",
                timestampMonotonicNs: timestampNs,
                validationStatus: .verifiedPublicAPI
            ))
            out.append(MetricSample(
                metric: "memory.swap.used",
                value: .integer(Int64(clamping: swap.usedBytes)),
                unit: .bytes,
                availability: .available,
                source: "sysctl.vm.swapusage",
                timestampMonotonicNs: timestampNs,
                validationStatus: .verifiedPublicAPI
            ))
            out.append(MetricSample(
                metric: "memory.swap.free",
                value: .integer(Int64(clamping: swap.freeBytes)),
                unit: .bytes,
                availability: .available,
                source: "sysctl.vm.swapusage",
                timestampMonotonicNs: timestampNs,
                validationStatus: .verifiedPublicAPI
            ))
        } catch let e as OverdriveError {
            out.append(MetricSample.unavailable(
                metric: "memory.swap",
                unit: .bytes,
                availability: .unavailable,
                source: "sysctl.vm.swapusage",
                timestampMonotonicNs: timestampNs,
                reason: e.description
            ))
        } catch {
            out.append(MetricSample.unavailable(
                metric: "memory.swap",
                unit: .bytes,
                availability: .unavailable,
                source: "sysctl.vm.swapusage",
                timestampMonotonicNs: timestampNs,
                reason: error.localizedDescription
            ))
        }

        // Memory pressure level (categorical)
        do {
            let lvl = try source.readMemoryPressureLevel()
            out.append(MetricSample(
                metric: "memory.pressure.level",
                value: .string(Self.mapPressureLevel(lvl)),
                unit: .categoricalState,
                availability: .available,
                source: "sysctl.kern.memorystatus_vm_pressure_level",
                timestampMonotonicNs: timestampNs,
                validationStatus: .verifiedPublicAPI
            ))
        } catch let e as OverdriveError {
            out.append(MetricSample.unavailable(
                metric: "memory.pressure.level",
                unit: .categoricalState,
                availability: .unavailable,
                source: "sysctl.kern.memorystatus_vm_pressure_level",
                timestampMonotonicNs: timestampNs,
                reason: e.description
            ))
        } catch {
            out.append(MetricSample.unavailable(
                metric: "memory.pressure.level",
                unit: .categoricalState,
                availability: .unavailable,
                source: "sysctl.kern.memorystatus_vm_pressure_level",
                timestampMonotonicNs: timestampNs,
                reason: error.localizedDescription
            ))
        }

        return out
    }
}
