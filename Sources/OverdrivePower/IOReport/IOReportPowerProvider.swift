import Foundation
import OverdriveCore
import OverdriveNativeBridge

public final class NativeIOReportDataSource: IOReportDataSource, @unchecked Sendable {
    public static let providerVersion = "2.0.0-filtered"
    private let lock = NSLock()
    private var ctx: OpaquePointer?
    private var _subscriptionInfo: IOReportSubscriptionInfo?

    public init() {}

    deinit {
        close()
    }

    public var subscriptionInfo: IOReportSubscriptionInfo? {
        lock.lock()
        defer { lock.unlock() }
        return _subscriptionInfo
    }

    public func open() throws {
        lock.lock()
        defer { lock.unlock() }
        if ctx != nil { return }

        var status = od_ioreport_status_t()
        guard let created = od_ioreport_create(&status) else {
            let reason = withUnsafePointer(to: &status.failure_reason) { ptr in
                ptr.withMemoryRebound(to: UInt8.self, capacity: 128) { bytes in
                    let buf = UnsafeBufferPointer(start: bytes, count: 128)
                    let len = buf.firstIndex(of: 0) ?? 128
                    return String(decoding: buf[..<len], as: UTF8.self)
                }
            }
            throw OverdriveError.unsupportedCapability("IOReport unavailable: \(reason)")
        }
        let signature = withUnsafePointer(to: &status.channel_signature) { ptr in
            ptr.withMemoryRebound(to: UInt8.self, capacity: 192) { bytes in
                let buf = UnsafeBufferPointer(start: bytes, count: 192)
                let len = buf.firstIndex(of: 0) ?? 192
                return String(decoding: buf[..<len], as: UTF8.self)
            }
        }
        _subscriptionInfo = IOReportSubscriptionInfo(
            providerVersion: Self.providerVersion,
            subscribedChannelCount: Int(status.subscribed_channel_count),
            channelSignature: signature
        )
        ctx = created
    }

    public func sampleEnergyDelta() throws -> EnergyDeltaSample {
        lock.lock()
        defer { lock.unlock() }
        guard let handle = ctx else {
            throw OverdriveError.unsupportedCapability("IOReport context not initialized")
        }

        var buf = [od_ioreport_energy_channel_t](repeating: od_ioreport_energy_channel_t(), count: 256)
        var count: UInt32 = 0
        var dtNs: UInt64 = 0
        let rc = buf.withUnsafeMutableBufferPointer { ptr in
            od_ioreport_sample_energy_delta(handle, ptr.baseAddress, UInt32(ptr.count), &count, &dtNs)
        }
        guard rc == 0 else {
            throw OverdriveError.nativeAPIFailure(api: "IOReportCreateSamplesDelta", code: rc, detail: "Sample delta failed")
        }
        let dtS = Double(dtNs) / 1_000_000_000.0
        guard dtS.isFinite && dtS > 0 else {
            throw OverdriveError.invalidMeasurement("Non-positive IOReport sampling interval")
        }

        var readings: [EnergyChannelReading] = []
        readings.reserveCapacity(Int(count))
        for i in 0..<Int(count) {
            let raw = buf[i]
            let name = withUnsafePointer(to: raw.name) { p in
                p.withMemoryRebound(to: UInt8.self, capacity: 64) { b in
                    let slice = UnsafeBufferPointer(start: b, count: 64)
                    return String(decoding: slice[..<(slice.firstIndex(of: 0) ?? 64)], as: UTF8.self)
                }
            }
            let unit = withUnsafePointer(to: raw.unit) { p in
                p.withMemoryRebound(to: UInt8.self, capacity: 16) { b in
                    let slice = UnsafeBufferPointer(start: b, count: 16)
                    return String(decoding: slice[..<(slice.firstIndex(of: 0) ?? 16)], as: UTF8.self)
                }
            }
            readings.append(EnergyChannelReading(
                name: name,
                unitLabel: unit,
                rawDelta: raw.raw_delta,
                isValid: raw.valid
            ))
        }
        return EnergyDeltaSample(elapsedSeconds: dtS, channels: readings)
    }

    public func close() {
        lock.lock()
        defer { lock.unlock() }
        if let handle = ctx {
            od_ioreport_destroy(handle)
            ctx = nil
        }
        _subscriptionInfo = nil
    }
}

/// Pure unit-aware extractor avoiding overlapping domains (never sums CPU Energy + ECPU/PCPU or GPU + GPU Energy).
public enum IOReportEnergyMath {
    public static func isExpectedChannelSignature(_ info: IOReportSubscriptionInfo) -> Bool {
        guard info.subscribedChannelCount >= 2 && info.subscribedChannelCount <= 4 else { return false }
        let parts = Set(info.channelSignature.split(separator: ",").map(String.init))
        let hasCPU = parts.contains("CPU Energy(mJ)")
        let hasGPU = parts.contains("GPU Energy(nJ)") || parts.contains("GPU(mJ)")
        return hasCPU && hasGPU
    }
    public static func extractCPUAndGPUWatts(from sample: EnergyDeltaSample) -> (cpu: Result<Double, OverdriveError>, gpu: Result<Double, OverdriveError>) {
        // Select canonical non-overlapping CPU domain: prefer "CPU Energy"
        let cpuResult: Result<Double, OverdriveError>
        let cpuMatches = sample.channels.filter { $0.name == "CPU Energy" }
        if cpuMatches.count > 1 {
            cpuResult = .failure(.invalidNativeResponse(api: "IOReport", detail: "Duplicate 'CPU Energy' channels"))
        } else if let ch = cpuMatches.first {
            if !ch.isValid {
                cpuResult = .failure(.invalidMeasurement("Invalid sentinel/negative value in 'CPU Energy' (\(ch.rawDelta))"))
            } else {
                do {
                    cpuResult = .success(try UnitConverter.energyToWatts(rawDelta: ch.rawDelta, unitLabel: ch.unitLabel, elapsedSeconds: sample.elapsedSeconds))
                } catch let e as OverdriveError {
                    cpuResult = .failure(e)
                } catch {
                    cpuResult = .failure(.invalidMeasurement(error.localizedDescription))
                }
            }
        } else {
            cpuResult = .failure(.unsupportedCapability("Channel 'CPU Energy' missing"))
        }

        // Select canonical non-overlapping GPU domain: prefer "GPU Energy" (nJ), else "GPU" (mJ). Never sum both.
        let gpuResult: Result<Double, OverdriveError>
        let gpuEnergyMatches = sample.channels.filter { $0.name == "GPU Energy" }
        let gpuFallbackMatches = sample.channels.filter { $0.name == "GPU" }
        let selectedGPU: [EnergyChannelReading] = !gpuEnergyMatches.isEmpty ? gpuEnergyMatches : gpuFallbackMatches

        if selectedGPU.count > 1 {
            gpuResult = .failure(.invalidNativeResponse(api: "IOReport", detail: "Duplicate GPU energy channels"))
        } else if let ch = selectedGPU.first {
            if !ch.isValid {
                gpuResult = .failure(.invalidMeasurement("Invalid sentinel/negative value in '\(ch.name)' (\(ch.rawDelta))"))
            } else {
                do {
                    gpuResult = .success(try UnitConverter.energyToWatts(rawDelta: ch.rawDelta, unitLabel: ch.unitLabel, elapsedSeconds: sample.elapsedSeconds))
                } catch let e as OverdriveError {
                    gpuResult = .failure(e)
                } catch {
                    gpuResult = .failure(.invalidMeasurement(error.localizedDescription))
                }
            }
        } else {
            gpuResult = .failure(.unsupportedCapability("GPU energy channel missing"))
        }

        return (cpuResult, gpuResult)
    }
}

public actor ExperimentalPowerProvider {
    private let dataSource: IOReportDataSource
    private let isVerifiedIdleEnvironment: Bool
    private let validationScope: String
    private var isOpen = false
    private var permanentlyDisabledReason: String?

    public init(
        dataSource: IOReportDataSource = NativeIOReportDataSource(),
        hostModel: String = CapabilityRegistry.detectHostProfile().modelIdentifier,
        osVersion: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion,
        osBuild: String = CapabilityRegistry.detectHostProfile().osBuild
    ) {
        self.dataSource = dataSource
        let matchesVerifiedOS = (
            osVersion.majorVersion == 26 &&
            osVersion.minorVersion == 7 &&
            osVersion.patchVersion == 2 &&
            osBuild == "25G332"
        )
        let verified = (hostModel == "Mac17,2" && matchesVerifiedOS)
        self.isVerifiedIdleEnvironment = verified
        let osStr = "\(osVersion.majorVersion).\(osVersion.minorVersion).\(osVersion.patchVersion) (\(osBuild))"
        self.validationScope = verified
            ? "Reference-cross-validated at idle ONLY on Mac17,2 / macOS \(osStr); active gaming loads uncalibrated"
            : "Experimental on unvalidated environment (\(hostModel) / macOS \(osStr)); not cross-validated"
    }

    public func initializeIfNeeded() -> Bool {
        if permanentlyDisabledReason != nil { return false }
        if isOpen { return true }
        do {
            try dataSource.open()
            isOpen = true
            return true
        } catch {
            permanentlyDisabledReason = error.localizedDescription
            return false
        }
    }

    public func sample(timestampNs: UInt64) -> (metrics: [MetricSample], statusDescription: String) {
        if let disabled = permanentlyDisabledReason {
            return ([
                MetricSample.unavailable(
                    metric: "power.cpu.experimental",
                    unit: .watts,
                    availability: .unsupported,
                    source: "IOReport.EnergyModel (private)",
                    timestampMonotonicNs: timestampNs,
                    validationStatus: .experimentalUnvalidated,
                    reason: disabled
                ),
                MetricSample.unavailable(
                    metric: "power.gpu.experimental",
                    unit: .watts,
                    availability: .unsupported,
                    source: "IOReport.EnergyModel (private)",
                    timestampMonotonicNs: timestampNs,
                    validationStatus: .experimentalUnvalidated,
                    reason: disabled
                )
            ], "disabled: \(disabled)")
        }

        guard isOpen || initializeIfNeeded() else {
            let reason = permanentlyDisabledReason ?? "IOReport initialization failed"
            return ([
                MetricSample.unavailable(
                    metric: "power.cpu.experimental",
                    unit: .watts,
                    availability: .unsupported,
                    source: "IOReport.EnergyModel (private)",
                    timestampMonotonicNs: timestampNs,
                    validationStatus: .experimentalUnvalidated,
                    reason: reason
                )
            ], "failed")
        }

        do {
            let delta = try dataSource.sampleEnergyDelta()
            let (cpuRes, gpuRes) = IOReportEnergyMath.extractCPUAndGPUWatts(from: delta)
            let subInfo = dataSource.subscriptionInfo
            let signatureVerified = subInfo.map { IOReportEnergyMath.isExpectedChannelSignature($0) } ?? true
            let sigTag: String
            if let info = subInfo {
                sigTag = "provider=\(info.providerVersion), ch=\(info.subscribedChannelCount) [\(info.channelSignature)]"
            } else {
                sigTag = "provider=mock"
            }
            let canClaimIdleValidated = isVerifiedIdleEnvironment && signatureVerified
            let effectiveScope = signatureVerified
                ? validationScope
                : "Unverified IOReport channel signature (\(subInfo?.channelSignature ?? "unknown")); downgraded"

            func toSample(metric: String, res: Result<Double, OverdriveError>) -> MetricSample {
                switch res {
                case .success(let watts):
                    return MetricSample(
                        metric: metric,
                        value: .double(watts),
                        unit: .watts,
                        availability: .experimental,
                        source: "IOReport.EnergyModel (private; \(sigTag); \(effectiveScope))",
                        timestampMonotonicNs: timestampNs,
                        intervalSeconds: delta.elapsedSeconds,
                        validationStatus: canClaimIdleValidated ? .referenceCrossValidatedAtIdle : .experimentalUnvalidated
                    )
                case .failure(let err):
                    return MetricSample.unavailable(
                        metric: metric,
                        unit: .watts,
                        availability: .invalidMeasurement,
                        source: "IOReport.EnergyModel (private; \(sigTag))",
                        timestampMonotonicNs: timestampNs,
                        intervalSeconds: delta.elapsedSeconds,
                        validationStatus: .experimentalUnvalidated,
                        reason: err.description
                    )
                }
            }

            let statusDesc = signatureVerified ? "experimental_ok (\(sigTag))" : "experimental_unverified_signature (\(sigTag))"
            return ([
                toSample(metric: "power.cpu.experimental", res: cpuRes),
                toSample(metric: "power.gpu.experimental", res: gpuRes)
            ], statusDesc)
        } catch let e as OverdriveError {
            return ([
                MetricSample.unavailable(
                    metric: "power.cpu.experimental",
                    unit: .watts,
                    availability: .invalidMeasurement,
                    source: "IOReport.EnergyModel (private)",
                    timestampMonotonicNs: timestampNs,
                    validationStatus: .experimentalUnvalidated,
                    reason: e.description
                ),
                MetricSample.unavailable(
                    metric: "power.gpu.experimental",
                    unit: .watts,
                    availability: .invalidMeasurement,
                    source: "IOReport.EnergyModel (private)",
                    timestampMonotonicNs: timestampNs,
                    validationStatus: .experimentalUnvalidated,
                    reason: e.description
                )
            ], "error: \(e.category)")
        } catch {
            return ([], "error: \(error.localizedDescription)")
        }
    }

    public func shutdown() {
        if isOpen {
            dataSource.close()
            isOpen = false
        }
    }
}
