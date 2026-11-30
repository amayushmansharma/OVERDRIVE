import Testing
import Foundation
@testable import OverdriveTelemetry
@testable import OverdriveCore

private final class MockCPUSource: CPUTickSource, @unchecked Sendable {
    var systemQueue: [Result<CPUTickSnapshot, Error>] = []
    var coreQueue: [Result<[CPUTickSnapshot], Error>] = []

    func readSystemTicks() throws -> CPUTickSnapshot {
        try systemQueue.removeFirst().get()
    }
    func readPerCoreTicks() throws -> [CPUTickSnapshot] {
        try coreQueue.removeFirst().get()
    }
}

private final class MockProcessSource: ProcessMetricsSource, @unchecked Sendable {
    var queue: [Result<ProcessSnapshot, Error>] = []
    func readProcess(pid: Int32) throws -> ProcessSnapshot {
        try queue.removeFirst().get()
    }
}

private struct MockMemorySource: MemoryTelemetrySource {
    var vmResult: Result<RawVMStats, Error>
    var swapResult: Result<RawSwapUsage, Error>
    var pressureResult: Result<Int32, Error>

    func readPhysicalMemoryBytes() -> UInt64 { 17_179_869_184 }
    func readVMStats() throws -> RawVMStats { try vmResult.get() }
    func readSwapUsage() throws -> RawSwapUsage { try swapResult.get() }
    func readMemoryPressureLevel() throws -> Int32 { try pressureResult.get() }
}

private struct MockThermalSource: ThermalStateSource {
    let state: ProcessInfo.ThermalState
    let lpm: Bool
    func readThermalState() -> ProcessInfo.ThermalState { state }
    func isLowPowerModeEnabled() -> Bool { lpm }
}

@Suite("OverdriveTelemetry Tests")
struct OverdriveTelemetryTests {
    @Test("CPU math computes exact delta and handles 32-bit rollover")
    func cpuDeltaAndRollover() throws {
        let a = CPUTickSnapshot(user: 100, system: 50, idle: 850, nice: 0)
        let b = CPUTickSnapshot(user: 200, system: 100, idle: 1700, nice: 0)
        let res = try CPUTickMath.computeDelta(previous: a, current: b)
        #expect(abs(res.busyPercent - 15.0) < 1e-6)
        #expect(abs(res.idlePercent - 85.0) < 1e-6)

        // 32-bit rollover
        let r1 = CPUTickSnapshot(user: UInt64(UInt32.max - 9), system: 0, idle: 100, nice: 0)
        let r2 = CPUTickSnapshot(user: 10, system: 0, idle: 180, nice: 0) // user delta = 20, idle delta = 80
        let rollRes = try CPUTickMath.computeDelta(previous: r1, current: r2)
        #expect(abs(rollRes.busyPercent - 20.0) < 1e-6)
    }

    @Test("CPU math rejects zero tick delta and 64-bit counter reset")
    func cpuZeroAndReset() {
        let same = CPUTickSnapshot(user: 10, system: 10, idle: 10, nice: 0)
        #expect(throws: OverdriveError.self) {
            try CPUTickMath.computeDelta(previous: same, current: same)
        }
        let hi = CPUTickSnapshot(user: UInt64(UInt32.max) + 500, system: 0, idle: 100, nice: 0)
        let lo = CPUTickSnapshot(user: UInt64(UInt32.max) + 100, system: 0, idle: 200, nice: 0)
        #expect(throws: OverdriveError.self) {
            try CPUTickMath.computeDelta(previous: hi, current: lo)
        }
    }

    @Test("CPU tracker emits insufficient_samples on first read and detects core count change")
    func cpuBaselineAndTopologyChange() {
        let mock = MockCPUSource()
        mock.systemQueue = [
            .success(CPUTickSnapshot(user: 10, system: 5, idle: 85, nice: 0)),
            .success(CPUTickSnapshot(user: 30, system: 15, idle: 155, nice: 0))
        ]
        mock.coreQueue = [
            .success([CPUTickSnapshot(user: 10, system: 0, idle: 90, nice: 0)]),
            .success([
                CPUTickSnapshot(user: 20, system: 0, idle: 180, nice: 0),
                CPUTickSnapshot(user: 5, system: 0, idle: 95, nice: 0)
            ])
        ]
        let tracker = CPUTelemetryTracker(source: mock)
        let first = tracker.sample(timestampNs: 1_000_000_000)
        #expect(first.first(where: { $0.metric == "cpu.utilization.system" })?.availability == .insufficientSamples)

        let second = tracker.sample(timestampNs: 2_000_000_000)
        let sys = second.first(where: { $0.metric == "cpu.utilization.system" })
        #expect(sys?.availability == .available)
        let coreErr = second.first(where: { $0.metric == "cpu.utilization.per_core" })
        #expect(coreErr?.availability == .invalidMeasurement)
    }

    @Test("Process CPU allows >100% of one core and resets baseline on PID reuse")
    func processMulticoreAndPIDReuse() throws {
        let p1 = ProcessSnapshot(pid: 500, startTimeSec: 1000, startTimeUsec: 100, userTimeNs: 0, systemTimeNs: 0, physFootprintBytes: 1024, residentSizeBytes: 2048)
        let p2 = ProcessSnapshot(pid: 500, startTimeSec: 1000, startTimeUsec: 100, userTimeNs: 2_500_000_000, systemTimeNs: 500_000_000, physFootprintBytes: 1024, residentSizeBytes: 2048)
        let util = try ProcessCPUMath.computeDelta(previous: p1, current: p2, elapsedNs: 1_000_000_000, logicalCPUs: 10)
        #expect(abs(util.percentOneCore - 300.0) < 1e-6)
        #expect(abs(util.percentTotalCapacity - 30.0) < 1e-6)

        // PID reuse via ProcessTelemetryTracker (same-second microsecond precision!)
        let procMock = MockProcessSource()
        procMock.queue = [
            .success(p1),
            .success(ProcessSnapshot(pid: 500, startTimeSec: 1000, startTimeUsec: 900, userTimeNs: 100, systemTimeNs: 0, physFootprintBytes: 512, residentSizeBytes: 512)),
            .failure(OverdriveError.processDisappeared(pid: 500))
        ]
        let tracker = ProcessTelemetryTracker(source: procMock, logicalCPUs: 10)
        _ = tracker.sample(pid: 500, timestampNs: 1_000_000_000)
        let reused = tracker.sample(pid: 500, timestampNs: 2_000_000_000)
        #expect(reused.first(where: { $0.metric == "self.cpu.utilization_one_core" })?.failureReason == "pid_reused_or_identity_changed_baseline_reset")
        let exited = tracker.sample(pid: 500, timestampNs: 3_000_000_000)
        #expect(exited.first(where: { $0.metric == "self.cpu.utilization_one_core" })?.availability == .unavailable)
    }

    @Test("Memory provider isolates partial failures and prevents double counting")
    func memoryProviderFailureIsolation() {
        let memSource = MockMemorySource(
            vmResult: .success(RawVMStats(pageSize: 16384, freePages: 10, activePages: 20, inactivePages: 30, wiredPages: 40, compressorPages: 50, purgeablePages: 5, speculativePages: 2)),
            swapResult: .failure(OverdriveError.nativeAPIFailure(api: "sysctl", code: -1, detail: "mock fail")),
            pressureResult: .success(99) // unknown level
        )
        let provider = MemoryTelemetryProvider(source: memSource)
        let metrics = provider.sample(timestampNs: 100)
        #expect(metrics.first(where: { $0.metric == "memory.vm.active" })?.value == .integer(20 * 16384))
        #expect(metrics.first(where: { $0.metric == "memory.swap" })?.availability == .unavailable)
        #expect(metrics.first(where: { $0.metric == "memory.pressure.level" })?.value == .string("unknown(99)"))
    }

    @Test("Thermal provider maps ProcessInfo.ThermalState accurately")
    func thermalProvider() {
        let p = ThermalTelemetryProvider(source: MockThermalSource(state: .serious, lpm: true))
        let samples = p.sample(timestampNs: 100)
        #expect(samples.first(where: { $0.metric == "thermal.state" })?.value == .string("serious"))
        #expect(samples.first(where: { $0.metric == "power.low_power_mode" })?.value == .boolean(true))
    }

    @Test("Live host hardware telemetry sampling produces real non-empty system metrics")
    func liveHostIntegration() async throws {
        actor Collector {
            var items: [TelemetrySnapshot] = []
            func append(_ s: TelemetrySnapshot) { items.append(s) }
        }
        let collector = Collector()
        let coord = try SamplingCoordinator(intervalMs: 250)
        try await coord.run(maxSamples: 2, maxDurationSeconds: nil) { snap in
            await collector.append(snap)
        }
        let snapshots = await collector.items
        #expect(snapshots.count == 2)
        let s2 = snapshots[1]
        let sysCPU = s2.metrics.first(where: { $0.metric == "cpu.utilization.system" })
        #expect(sysCPU?.availability == .available)
        let memActive = s2.metrics.first(where: { $0.metric == "memory.vm.active" })
        #expect(memActive?.availability == .available)
        let thermal = s2.metrics.first(where: { $0.metric == "thermal.state" })
        #expect(thermal?.availability == .available)
    }

    @Test("Regression OD-P2-04: LibprocProcessSource CPU time matches getrusage(RUSAGE_SELF) nanoseconds")
    func processCPUTimeMatchesGetrusage() throws {
        let libproc = LibprocProcessSource()
        var r0 = rusage()
        #expect(getrusage(RUSAGE_SELF, &r0) == 0)
        let p0 = try libproc.readProcess(pid: getpid())

        // Short ~30ms CPU work to produce measurable user ticks
        var acc: Double = 1.0
        for i in 1..<800_000 {
            acc = (acc * 1.000001).truncatingRemainder(dividingBy: 997.0) + Double(i % 7)
        }
        #expect(acc >= 0)

        var r1 = rusage()
        #expect(getrusage(RUSAGE_SELF, &r1) == 0)
        let p1 = try libproc.readProcess(pid: getpid())

        let ru0Ns = Double(r0.ru_utime.tv_sec + r0.ru_stime.tv_sec) * 1e9 + Double(r0.ru_utime.tv_usec + r0.ru_stime.tv_usec) * 1e3
        let ru1Ns = Double(r1.ru_utime.tv_sec + r1.ru_stime.tv_sec) * 1e9 + Double(r1.ru_utime.tv_usec + r1.ru_stime.tv_usec) * 1e3
        let getrusageDeltaNs = ru1Ns - ru0Ns
        let libprocDeltaNs = Double(p1.totalCPUTimeNs - p0.totalCPUTimeNs)

        #expect(getrusageDeltaNs > 1_000_000)
        let ratio = libprocDeltaNs / getrusageDeltaNs
        #expect(ratio > 0.7 && ratio < 1.3)
    }

    @Test("External PID uses target_process namespace and provider statuses reflect failures and warmup")
    func externalPIDNamespaceAndProviderStatuses() async throws {
        let mockProc = MockProcessSource()
        mockProc.queue = [
            .success(ProcessSnapshot(pid: 999, startTimeSec: 123, startTimeUsec: 456, userTimeNs: 0, systemTimeNs: 0, physFootprintBytes: 100, residentSizeBytes: 200)),
            .failure(OverdriveError.permissionDenied("EPERM"))
        ]
        let mockMem = MockMemorySource(
            vmResult: .success(RawVMStats(pageSize: 16384, freePages: 1, activePages: 2, inactivePages: 3, wiredPages: 4, compressorPages: 5, purgeablePages: 0, speculativePages: 0)),
            swapResult: .failure(OverdriveError.nativeAPIFailure(api: "sysctl", code: -1, detail: "fail")),
            pressureResult: .success(1)
        )
        let coord = try SamplingCoordinator(
            intervalMs: 250,
            target: .externalPID(999),
            memorySource: mockMem,
            processSource: mockProc
        )
        let s0 = await coord.collectOnce(sessionId: "s", sampleIndex: 0)
        #expect(s0.targetProcess.isSelf == false)
        #expect(s0.targetProcess.metricNamespace == "target_process")
        #expect(s0.metrics.contains(where: { $0.metric == "target_process.memory.phys_footprint" }))
        #expect(!s0.metrics.contains(where: { $0.metric.hasPrefix("self.") }))
        #expect(s0.providerStatuses.first(where: { $0.provider == "cpu" })?.status == "warming_up")
        #expect(s0.providerStatuses.first(where: { $0.provider == "memory" })?.status == "partial")

        let s1 = await coord.collectOnce(sessionId: "s", sampleIndex: 1)
        #expect(s1.providerStatuses.first(where: { $0.provider == "process" })?.status == "failed")

        let selfCoord = try SamplingCoordinator(intervalMs: 250, target: .selfProcess)
        let selfSnap = await selfCoord.collectOnce(sessionId: "s", sampleIndex: 0)
        #expect(selfSnap.targetProcess.startTimeSec != nil)
        #expect(selfSnap.targetProcess.startTimeUsec != nil)
    }

    @Test("Process subquery status separates partial taskinfo failure from valid zero resident size")
    func processSubqueryStatusSemantics() {
        let procMock = MockProcessSource()
        procMock.queue = [
            .success(ProcessSnapshot(
                pid: 777,
                identityStatus: .valid,
                startTimeSec: 500,
                startTimeUsec: 10,
                rusageStatus: .valid,
                userTimeNs: 1_000_000,
                systemTimeNs: 0,
                physFootprintBytes: 4096,
                taskinfoStatus: .permissionDenied,
                taskinfoErrno: EPERM,
                residentSizeBytes: 0
            )),
            .success(ProcessSnapshot(
                pid: 777,
                identityStatus: .valid,
                startTimeSec: 500,
                startTimeUsec: 10,
                rusageStatus: .valid,
                userTimeNs: 2_000_000,
                systemTimeNs: 0,
                physFootprintBytes: 4096,
                taskinfoStatus: .valid,
                residentSizeBytes: 0
            )),
            .success(ProcessSnapshot(
                pid: 777,
                identityStatus: .valid,
                startTimeSec: 500,
                startTimeUsec: 10,
                rusageStatus: .permissionDenied,
                rusageErrno: EPERM,
                userTimeNs: 0,
                systemTimeNs: 0,
                physFootprintBytes: 0,
                taskinfoStatus: .permissionDenied,
                taskinfoErrno: EPERM,
                residentSizeBytes: 0
            ))
        ]
        let tracker = ProcessTelemetryTracker(source: procMock, logicalCPUs: 10)
        let first = tracker.sample(pid: 777, timestampNs: 1_000_000_000, metricPrefix: "target_process")
        #expect(first.first(where: { $0.metric == "target_process.memory.phys_footprint" })?.availability == .available)
        let deniedRes = first.first(where: { $0.metric == "target_process.memory.resident" })
        #expect(deniedRes?.availability == .permissionDenied)
        #expect(deniedRes?.value == nil)

        let second = tracker.sample(pid: 777, timestampNs: 2_000_000_000, metricPrefix: "target_process")
        let zeroRes = second.first(where: { $0.metric == "target_process.memory.resident" })
        #expect(zeroRes?.availability == .available)
        #expect(zeroRes?.value == .integer(0))
        #expect(second.first(where: { $0.metric == "target_process.cpu.utilization_one_core" })?.availability == .available)

        let third = tracker.sample(pid: 777, timestampNs: 3_000_000_000, metricPrefix: "target_process")
        #expect(third.first(where: { $0.metric == "target_process.cpu.utilization_one_core" })?.availability == .permissionDenied)
        #expect(third.first(where: { $0.metric == "target_process.memory.phys_footprint" })?.availability == .permissionDenied)
    }
}
