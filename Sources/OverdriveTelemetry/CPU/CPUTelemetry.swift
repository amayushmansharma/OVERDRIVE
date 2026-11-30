import Foundation
import OverdriveCore
import OverdriveNativeBridge

public struct CPUTickSnapshot: Sendable, Equatable {
    public let user: UInt64
    public let system: UInt64
    public let idle: UInt64
    public let nice: UInt64

    public init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }
}

public struct CPUUtilizationResult: Sendable, Equatable {
    public let busyPercent: Double
    public let userPercent: Double
    public let systemPercent: Double
    public let idlePercent: Double
}

/// Pure mathematical CPU delta calculator (independent of Mach system calls for deterministic unit testing).
public enum CPUTickMath {
    /// Computes CPU utilization from two cumulative 32-bit-backed Mach tick snapshots.
    /// Uses 32-bit modular wrapping (`UInt32`) for genuine 32-bit `natural_t` rollover while rejecting invalid >32-bit deltas.
    public static func computeDelta(previous: CPUTickSnapshot, current: CPUTickSnapshot) throws -> CPUUtilizationResult {
        func tickDelta(_ prev: UInt64, _ curr: UInt64) throws -> UInt64 {
            if prev > UInt64(UInt32.max) || curr > UInt64(UInt32.max) {
                if curr < prev {
                    throw OverdriveError.counterReset("64-bit counter decreased (\(prev) -> \(curr))")
                }
                return curr - prev
            }
            let p32 = UInt32(prev)
            let c32 = UInt32(curr)
            return UInt64(c32 &- p32)
        }

        let du = try tickDelta(previous.user, current.user)
        let ds = try tickDelta(previous.system, current.system)
        let di = try tickDelta(previous.idle, current.idle)
        let dn = try tickDelta(previous.nice, current.nice)

        let (busy1, ov1) = du.addingReportingOverflow(ds)
        let (busy, ov2) = busy1.addingReportingOverflow(dn)
        let (total, ov3) = busy.addingReportingOverflow(di)
        guard !ov1 && !ov2 && !ov3 else {
            throw OverdriveError.counterOverflow("CPU tick sum overflow")
        }
        guard total > 0 else {
            throw OverdriveError.insufficientSamples("Zero CPU tick delta between samples")
        }

        let totalD = Double(total)
        let busyPct = (Double(busy) / totalD) * 100.0
        let userPct = (Double(du) / totalD) * 100.0
        let sysPct = (Double(ds) / totalD) * 100.0
        let idlePct = (Double(di) / totalD) * 100.0

        guard busyPct.isFinite && userPct.isFinite && sysPct.isFinite && idlePct.isFinite else {
            throw OverdriveError.invalidMeasurement("Non-finite CPU percentage")
        }
        return CPUUtilizationResult(
            busyPercent: busyPct,
            userPercent: userPct,
            systemPercent: sysPct,
            idlePercent: idlePct
        )
    }
}

public protocol CPUTickSource: Sendable {
    func readSystemTicks() throws -> CPUTickSnapshot
    func readPerCoreTicks() throws -> [CPUTickSnapshot]
}

public struct MachCPUTickSource: CPUTickSource {
    public init() {}

    public func readSystemTicks() throws -> CPUTickSnapshot {
        var ticks = od_cpu_ticks_t()
        let rc = od_read_system_cpu_ticks(&ticks)
        guard rc == 0 else {
            throw OverdriveError.nativeAPIFailure(api: "host_statistics64(HOST_CPU_LOAD_INFO)", code: rc, detail: "Mach call failed")
        }
        return CPUTickSnapshot(user: ticks.user, system: ticks.system, idle: ticks.idle, nice: ticks.nice)
    }

    public func readPerCoreTicks() throws -> [CPUTickSnapshot] {
        var buf = [od_cpu_ticks_t](repeating: od_cpu_ticks_t(), count: 256)
        var coreCount: UInt32 = 0
        let rc = buf.withUnsafeMutableBufferPointer { ptr in
            od_read_per_core_cpu_ticks(ptr.baseAddress, UInt32(ptr.count), &coreCount)
        }
        guard rc == 0 && coreCount > 0 else {
            throw OverdriveError.nativeAPIFailure(api: "host_processor_info(PROCESSOR_CPU_LOAD_INFO)", code: rc, detail: "Mach per-core call failed")
        }
        return (0..<Int(coreCount)).map { i in
            CPUTickSnapshot(user: buf[i].user, system: buf[i].system, idle: buf[i].idle, nice: buf[i].nice)
        }
    }
}

public final class CPUTelemetryTracker {
    private let source: CPUTickSource
    private var prevSystem: (ticks: CPUTickSnapshot, tsNs: UInt64)?
    private var prevCores: (ticks: [CPUTickSnapshot], tsNs: UInt64)?

    public init(source: CPUTickSource = MachCPUTickSource()) {
        self.source = source
    }

    public func sample(timestampNs: UInt64) -> [MetricSample] {
        var metrics: [MetricSample] = []

        // System CPU
        do {
            let currentSys = try source.readSystemTicks()
            if let prev = prevSystem, timestampNs > prev.tsNs {
                let dt = Double(timestampNs - prev.tsNs) / 1_000_000_000.0
                do {
                    let res = try CPUTickMath.computeDelta(previous: prev.ticks, current: currentSys)
                    prevSystem = (currentSys, timestampNs)
                    metrics.append(MetricSample(
                        metric: "cpu.utilization.system",
                        value: .double(res.busyPercent),
                        unit: .percentTotalCapacity,
                        availability: .available,
                        source: "mach.host_statistics64",
                        timestampMonotonicNs: timestampNs,
                        intervalSeconds: dt,
                        validationStatus: .verifiedPublicAPI
                    ))
                    metrics.append(MetricSample(
                        metric: "cpu.utilization.system.user",
                        value: .double(res.userPercent),
                        unit: .percentTotalCapacity,
                        availability: .available,
                        source: "mach.host_statistics64",
                        timestampMonotonicNs: timestampNs,
                        intervalSeconds: dt,
                        validationStatus: .verifiedPublicAPI
                    ))
                    metrics.append(MetricSample(
                        metric: "cpu.utilization.system.kernel",
                        value: .double(res.systemPercent),
                        unit: .percentTotalCapacity,
                        availability: .available,
                        source: "mach.host_statistics64",
                        timestampMonotonicNs: timestampNs,
                        intervalSeconds: dt,
                        validationStatus: .verifiedPublicAPI
                    ))
                } catch let e as OverdriveError {
                    prevSystem = (currentSys, timestampNs)
                    metrics.append(MetricSample.unavailable(
                        metric: "cpu.utilization.system",
                        unit: .percentTotalCapacity,
                        availability: .invalidMeasurement,
                        source: "mach.host_statistics64",
                        timestampMonotonicNs: timestampNs,
                        intervalSeconds: dt,
                        reason: e.description
                    ))
                }
            } else {
                prevSystem = (currentSys, timestampNs)
                metrics.append(MetricSample.unavailable(
                    metric: "cpu.utilization.system",
                    unit: .percentTotalCapacity,
                    availability: .insufficientSamples,
                    source: "mach.host_statistics64",
                    timestampMonotonicNs: timestampNs,
                    reason: "initial_baseline_sample"
                ))
            }
        } catch let e as OverdriveError {
            metrics.append(MetricSample.unavailable(
                metric: "cpu.utilization.system",
                unit: .percentTotalCapacity,
                availability: .unavailable,
                source: "mach.host_statistics64",
                timestampMonotonicNs: timestampNs,
                reason: e.description
            ))
        } catch {
            metrics.append(MetricSample.unavailable(
                metric: "cpu.utilization.system",
                unit: .percentTotalCapacity,
                availability: .unavailable,
                source: "mach.host_statistics64",
                timestampMonotonicNs: timestampNs,
                reason: error.localizedDescription
            ))
        }

        // Per-core CPU (logical core IDs only — never fabricate P/E labels)
        do {
            let currentCores = try source.readPerCoreTicks()
            if let prev = prevCores, timestampNs > prev.tsNs {
                let dt = Double(timestampNs - prev.tsNs) / 1_000_000_000.0
                if prev.ticks.count != currentCores.count {
                    prevCores = (currentCores, timestampNs)
                    metrics.append(MetricSample.unavailable(
                        metric: "cpu.utilization.per_core",
                        unit: .percentOneCore,
                        availability: .invalidMeasurement,
                        source: "mach.host_processor_info",
                        timestampMonotonicNs: timestampNs,
                        intervalSeconds: dt,
                        reason: "core_count_changed (\(prev.ticks.count) -> \(currentCores.count))"
                    ))
                } else {
                    for idx in 0..<currentCores.count {
                        do {
                            let res = try CPUTickMath.computeDelta(previous: prev.ticks[idx], current: currentCores[idx])
                            metrics.append(MetricSample(
                                metric: "cpu.utilization.core.\(idx)",
                                value: .double(res.busyPercent),
                                unit: .percentOneCore,
                                availability: .available,
                                source: "mach.host_processor_info",
                                timestampMonotonicNs: timestampNs,
                                intervalSeconds: dt,
                                validationStatus: .verifiedPublicAPI
                            ))
                        } catch let e as OverdriveError {
                            metrics.append(MetricSample.unavailable(
                                metric: "cpu.utilization.core.\(idx)",
                                unit: .percentOneCore,
                                availability: .invalidMeasurement,
                                source: "mach.host_processor_info",
                                timestampMonotonicNs: timestampNs,
                                intervalSeconds: dt,
                                reason: e.description
                            ))
                        }
                    }
                    prevCores = (currentCores, timestampNs)
                }
            } else {
                prevCores = (currentCores, timestampNs)
                metrics.append(MetricSample.unavailable(
                    metric: "cpu.utilization.per_core",
                    unit: .percentOneCore,
                    availability: .insufficientSamples,
                    source: "mach.host_processor_info",
                    timestampMonotonicNs: timestampNs,
                    reason: "initial_baseline_sample"
                ))
            }
        } catch let e as OverdriveError {
            metrics.append(MetricSample.unavailable(
                metric: "cpu.utilization.per_core",
                unit: .percentOneCore,
                availability: .unavailable,
                source: "mach.host_processor_info",
                timestampMonotonicNs: timestampNs,
                reason: e.description
            ))
        } catch {
            metrics.append(MetricSample.unavailable(
                metric: "cpu.utilization.per_core",
                unit: .percentOneCore,
                availability: .unavailable,
                source: "mach.host_processor_info",
                timestampMonotonicNs: timestampNs,
                reason: error.localizedDescription
            ))
        }

        return metrics
    }
}
