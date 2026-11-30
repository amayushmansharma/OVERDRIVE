import Foundation
import OverdriveCore
import OverdriveNativeBridge

public enum SubqueryStatus: String, Codable, Sendable, Equatable {
    case valid = "valid"
    case permissionDenied = "permission_denied"
    case processDisappeared = "process_disappeared"
    case unsupported = "unsupported"
    case invalidResponse = "invalid_response"

    public init(nativeStatus: od_subquery_status_t) {
        switch nativeStatus {
        case OD_SUBQUERY_VALID: self = .valid
        case OD_SUBQUERY_PERMISSION_DENIED: self = .permissionDenied
        case OD_SUBQUERY_PROCESS_DISAPPEARED: self = .processDisappeared
        case OD_SUBQUERY_UNSUPPORTED: self = .unsupported
        default: self = .invalidResponse
        }
    }

    public var metricAvailability: MetricAvailability {
        switch self {
        case .valid: return .available
        case .permissionDenied: return .permissionDenied
        case .processDisappeared: return .unavailable
        case .unsupported: return .unsupported
        case .invalidResponse: return .invalidMeasurement
        }
    }
}

public struct ProcessIdentityStamp: Codable, Sendable, Equatable {
    public let pid: Int32
    public let startTvSec: UInt64
    public let startTvUsec: UInt64

    public init(pid: Int32, startTvSec: UInt64, startTvUsec: UInt64) {
        self.pid = pid
        self.startTvSec = startTvSec
        self.startTvUsec = startTvUsec
    }
}

public struct ProcessSnapshot: Sendable, Equatable {
    public let pid: Int32
    public let identityStatus: SubqueryStatus
    public let startTimeSec: UInt64?
    public let startTimeUsec: UInt64?

    public let rusageStatus: SubqueryStatus
    public let rusageErrno: Int32
    public let userTimeNs: UInt64
    public let systemTimeNs: UInt64
    public let physFootprintBytes: UInt64

    public let taskinfoStatus: SubqueryStatus
    public let taskinfoErrno: Int32
    public let residentSizeBytes: UInt64

    public init(
        pid: Int32,
        identityStatus: SubqueryStatus = .valid,
        startTimeSec: UInt64?,
        startTimeUsec: UInt64?,
        rusageStatus: SubqueryStatus = .valid,
        rusageErrno: Int32 = 0,
        userTimeNs: UInt64,
        systemTimeNs: UInt64,
        physFootprintBytes: UInt64,
        taskinfoStatus: SubqueryStatus = .valid,
        taskinfoErrno: Int32 = 0,
        residentSizeBytes: UInt64
    ) {
        self.pid = pid
        self.identityStatus = identityStatus
        self.startTimeSec = startTimeSec
        self.startTimeUsec = startTimeUsec
        self.rusageStatus = rusageStatus
        self.rusageErrno = rusageErrno
        self.userTimeNs = userTimeNs
        self.systemTimeNs = systemTimeNs
        self.physFootprintBytes = physFootprintBytes
        self.taskinfoStatus = taskinfoStatus
        self.taskinfoErrno = taskinfoErrno
        self.residentSizeBytes = residentSizeBytes
    }

    public var totalCPUTimeNs: UInt64 {
        userTimeNs &+ systemTimeNs
    }

    public var identityStamp: ProcessIdentityStamp? {
        guard identityStatus == .valid, let s = startTimeSec, let u = startTimeUsec else { return nil }
        return ProcessIdentityStamp(pid: pid, startTvSec: s, startTvUsec: u)
    }
}

public struct ProcessCPUUtilization: Sendable, Equatable {
    public let percentOneCore: Double
    public let percentTotalCapacity: Double
}

public enum ProcessCPUMath {
    public static func computeDelta(
        previous: ProcessSnapshot,
        current: ProcessSnapshot,
        elapsedNs: UInt64,
        logicalCPUs: Int32
    ) throws -> ProcessCPUUtilization {
        guard let prevID = previous.identityStamp, let currID = current.identityStamp else {
            throw OverdriveError.processIdentityChanged(pid: current.pid)
        }
        guard prevID == currID else {
            throw OverdriveError.processIdentityChanged(pid: current.pid)
        }
        guard previous.rusageStatus == .valid && current.rusageStatus == .valid else {
            throw OverdriveError.invalidMeasurement("rusage unavailable for CPU delta")
        }
        guard elapsedNs > 0 && logicalCPUs > 0 else {
            throw OverdriveError.invalidMeasurement("Elapsed time and logical CPU count must be positive")
        }
        guard current.totalCPUTimeNs >= previous.totalCPUTimeNs else {
            throw OverdriveError.counterReset("Process CPU time decreased")
        }
        let cpuDeltaNs = current.totalCPUTimeNs - previous.totalCPUTimeNs
        let oneCorePct = (Double(cpuDeltaNs) / Double(elapsedNs)) * 100.0
        let totalPct = oneCorePct / Double(logicalCPUs)
        guard oneCorePct.isFinite && totalPct.isFinite else {
            throw OverdriveError.invalidMeasurement("Non-finite process CPU utilization")
        }
        return ProcessCPUUtilization(percentOneCore: oneCorePct, percentTotalCapacity: totalPct)
    }
}

public protocol ProcessMetricsSource: Sendable {
    func readProcess(pid: Int32) throws -> ProcessSnapshot
}

public struct LibprocProcessSource: ProcessMetricsSource {
    public init() {}

    public func readProcess(pid: Int32) throws -> ProcessSnapshot {
        var raw = od_proc_metrics_t()
        let rc = od_read_process_metrics(pid, &raw)
        let idStatus = SubqueryStatus(nativeStatus: raw.identity_status)
        if rc != 0 && idStatus == .processDisappeared {
            throw OverdriveError.processDisappeared(pid: pid)
        }
        let ruStatus = SubqueryStatus(nativeStatus: raw.rusage_status)
        let tiStatus = SubqueryStatus(nativeStatus: raw.taskinfo_status)
        if ruStatus == .processDisappeared && tiStatus == .processDisappeared {
            throw OverdriveError.processDisappeared(pid: pid)
        }

        return ProcessSnapshot(
            pid: raw.pid,
            identityStatus: idStatus,
            startTimeSec: idStatus == .valid ? raw.start_tvsec : nil,
            startTimeUsec: idStatus == .valid ? raw.start_tvusec : nil,
            rusageStatus: ruStatus,
            rusageErrno: raw.rusage_errno,
            userTimeNs: raw.user_time_ns,
            systemTimeNs: raw.system_time_ns,
            physFootprintBytes: raw.phys_footprint_bytes,
            taskinfoStatus: tiStatus,
            taskinfoErrno: raw.taskinfo_errno,
            residentSizeBytes: raw.resident_size_bytes
        )
    }
}

public final class ProcessTelemetryTracker {
    private let source: ProcessMetricsSource
    private let logicalCPUs: Int32
    private var previousByPID: [Int32: (snapshot: ProcessSnapshot, tsNs: UInt64)] = [:]

    public init(source: ProcessMetricsSource = LibprocProcessSource(), logicalCPUs: Int32) {
        self.source = source
        self.logicalCPUs = logicalCPUs
    }

    public func sample(pid: Int32, timestampNs: UInt64, metricPrefix: String = "self") -> [MetricSample] {
        do {
            let current = try source.readProcess(pid: pid)
            var out: [MetricSample] = []

            // 1. Physical footprint (rusage_info_v4) — never emit 0 if subquery failed
            if current.rusageStatus == .valid {
                out.append(MetricSample(
                    metric: "\(metricPrefix).memory.phys_footprint",
                    value: .integer(Int64(clamping: current.physFootprintBytes)),
                    unit: .bytes,
                    availability: .available,
                    source: "libproc.proc_pid_rusage",
                    timestampMonotonicNs: timestampNs,
                    validationStatus: .verifiedPublicAPI
                ))
            } else {
                out.append(MetricSample.unavailable(
                    metric: "\(metricPrefix).memory.phys_footprint",
                    unit: .bytes,
                    availability: current.rusageStatus.metricAvailability,
                    source: "libproc.proc_pid_rusage",
                    timestampMonotonicNs: timestampNs,
                    reason: "rusage_\(current.rusageStatus.rawValue) (errno=\(current.rusageErrno))"
                ))
            }

            // 2. Resident memory (proc_taskinfo) — independent subquery; never emit 0 if subquery failed
            if current.taskinfoStatus == .valid {
                out.append(MetricSample(
                    metric: "\(metricPrefix).memory.resident",
                    value: .integer(Int64(clamping: current.residentSizeBytes)),
                    unit: .bytes,
                    availability: .available,
                    source: "libproc.proc_pidinfo(PROC_PIDTASKINFO)",
                    timestampMonotonicNs: timestampNs,
                    validationStatus: .verifiedPublicAPI
                ))
            } else {
                out.append(MetricSample.unavailable(
                    metric: "\(metricPrefix).memory.resident",
                    unit: .bytes,
                    availability: current.taskinfoStatus.metricAvailability,
                    source: "libproc.proc_pidinfo(PROC_PIDTASKINFO)",
                    timestampMonotonicNs: timestampNs,
                    reason: "taskinfo_\(current.taskinfoStatus.rawValue) (errno=\(current.taskinfoErrno))"
                ))
            }

            // 3. Process CPU (requires valid rusage AND valid full sec+usec identity)
            if current.rusageStatus != .valid {
                previousByPID.removeValue(forKey: pid)
                out.append(MetricSample.unavailable(
                    metric: "\(metricPrefix).cpu.utilization_one_core",
                    unit: .percentOneCore,
                    availability: current.rusageStatus.metricAvailability,
                    source: "libproc.proc_pid_rusage",
                    timestampMonotonicNs: timestampNs,
                    reason: "rusage_\(current.rusageStatus.rawValue) (errno=\(current.rusageErrno))"
                ))
                return out
            }

            if current.identityStatus != .valid {
                previousByPID.removeValue(forKey: pid)
                out.append(MetricSample.unavailable(
                    metric: "\(metricPrefix).cpu.utilization_one_core",
                    unit: .percentOneCore,
                    availability: current.identityStatus.metricAvailability,
                    source: "libproc.proc_pidinfo(PROC_PIDTBSDINFO)",
                    timestampMonotonicNs: timestampNs,
                    reason: "missing_start_identity (\(current.identityStatus.rawValue))"
                ))
                return out
            }

            if let prev = previousByPID[pid], timestampNs > prev.tsNs {
                let dtNs = timestampNs - prev.tsNs
                let dtS = Double(dtNs) / 1_000_000_000.0
                do {
                    let util = try ProcessCPUMath.computeDelta(
                        previous: prev.snapshot,
                        current: current,
                        elapsedNs: dtNs,
                        logicalCPUs: logicalCPUs
                    )
                    previousByPID[pid] = (current, timestampNs)
                    out.append(MetricSample(
                        metric: "\(metricPrefix).cpu.utilization_one_core",
                        value: .double(util.percentOneCore),
                        unit: .percentOneCore,
                        availability: .available,
                        source: "libproc.proc_pid_rusage",
                        timestampMonotonicNs: timestampNs,
                        intervalSeconds: dtS,
                        validationStatus: .verifiedPublicAPI
                    ))
                    out.append(MetricSample(
                        metric: "\(metricPrefix).cpu.utilization_total",
                        value: .double(util.percentTotalCapacity),
                        unit: .percentTotalCapacity,
                        availability: .available,
                        source: "libproc.proc_pid_rusage",
                        timestampMonotonicNs: timestampNs,
                        intervalSeconds: dtS,
                        validationStatus: .verifiedPublicAPI
                    ))
                } catch OverdriveError.processIdentityChanged {
                    previousByPID[pid] = (current, timestampNs)
                    out.append(MetricSample.unavailable(
                        metric: "\(metricPrefix).cpu.utilization_one_core",
                        unit: .percentOneCore,
                        availability: .insufficientSamples,
                        source: "libproc.proc_pid_rusage",
                        timestampMonotonicNs: timestampNs,
                        reason: "pid_reused_or_identity_changed_baseline_reset"
                    ))
                } catch let e as OverdriveError {
                    previousByPID[pid] = (current, timestampNs)
                    out.append(MetricSample.unavailable(
                        metric: "\(metricPrefix).cpu.utilization_one_core",
                        unit: .percentOneCore,
                        availability: .invalidMeasurement,
                        source: "libproc.proc_pid_rusage",
                        timestampMonotonicNs: timestampNs,
                        reason: e.description
                    ))
                }
            } else {
                previousByPID[pid] = (current, timestampNs)
                out.append(MetricSample.unavailable(
                    metric: "\(metricPrefix).cpu.utilization_one_core",
                    unit: .percentOneCore,
                    availability: .insufficientSamples,
                    source: "libproc.proc_pid_rusage",
                    timestampMonotonicNs: timestampNs,
                    reason: "initial_baseline_sample"
                ))
            }
            return out
        } catch OverdriveError.processDisappeared {
            previousByPID.removeValue(forKey: pid)
            return [MetricSample.unavailable(
                metric: "\(metricPrefix).cpu.utilization_one_core",
                unit: .percentOneCore,
                availability: .unavailable,
                source: "libproc.proc_pid_rusage",
                timestampMonotonicNs: timestampNs,
                reason: "process_exited_or_missing (pid=\(pid))"
            )]
        } catch let e as OverdriveError {
            return [MetricSample.unavailable(
                metric: "\(metricPrefix).cpu.utilization_one_core",
                unit: .percentOneCore,
                availability: .permissionDenied,
                source: "libproc.proc_pid_rusage",
                timestampMonotonicNs: timestampNs,
                reason: e.description
            )]
        } catch {
            return [MetricSample.unavailable(
                metric: "\(metricPrefix).cpu.utilization_one_core",
                unit: .percentOneCore,
                availability: .unavailable,
                source: "libproc.proc_pid_rusage",
                timestampMonotonicNs: timestampNs,
                reason: error.localizedDescription
            )]
        }
    }
}
