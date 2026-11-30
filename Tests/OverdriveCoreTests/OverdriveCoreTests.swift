import Testing
import Foundation
@testable import OverdriveCore

@Suite("OverdriveCore Tests")
struct OverdriveCoreTests {
    @Test("Unavailable metric serializes value as null with explicit metadata")
    func unavailableMetricJSON() throws {
        let sample = MetricSample.unavailable(
            metric: "cpu.utilization.system",
            unit: .percentTotalCapacity,
            availability: .insufficientSamples,
            source: "mach.host_statistics64",
            timestampMonotonicNs: 123_456,
            reason: "initial_sample_required"
        )
        let json = try SafeJSON.encodePretty(sample)
        #expect(json.contains("\"value\" : null"))
        #expect(json.contains("\"availability\" : \"insufficient_samples\""))
        #expect(json.contains("\"failure_reason\" : \"initial_sample_required\""))
    }

    @Test("Non-finite Double values are rejected by MetricValue and SafeJSON")
    func rejectNonFinite() {
        #expect(MetricValue(finiteDouble: .nan) == nil)
        #expect(MetricValue(finiteDouble: .infinity) == nil)
        #expect(MetricValue(finiteDouble: -.infinity) == nil)
        #expect(MetricValue(finiteDouble: 42.5) != nil)
    }

    @Test("Checked unit conversions reject overflow, zero elapsed time, and unknown units")
    func unitConversions() throws {
        #expect(try UnitConverter.pagesToBytes(pages: 4, pageSize: 16384) == 65536)
        #expect(throws: OverdriveError.self) {
            try UnitConverter.pagesToBytes(pages: UInt64.max, pageSize: 16384)
        }
        #expect(throws: OverdriveError.self) {
            try UnitConverter.pagesToBytes(pages: 1, pageSize: 0)
        }
        let wMJ = try UnitConverter.energyToWatts(rawDelta: 500, unitLabel: "mJ", elapsedSeconds: 2.0)
        #expect(abs(wMJ - 0.25) < 1e-9)
        let wUJ = try UnitConverter.energyToWatts(rawDelta: 1_000_000, unitLabel: "uJ", elapsedSeconds: 2.0)
        #expect(abs(wUJ - 0.5) < 1e-9)
        let wNJ = try UnitConverter.energyToWatts(rawDelta: 500_000_000, unitLabel: "nJ", elapsedSeconds: 1.0)
        #expect(abs(wNJ - 0.5) < 1e-9)

        #expect(throws: OverdriveError.self) {
            try UnitConverter.energyToWatts(rawDelta: Int64.min, unitLabel: "mJ", elapsedSeconds: 1.0)
        }
        #expect(throws: OverdriveError.self) {
            try UnitConverter.energyToWatts(rawDelta: 100, unitLabel: "kJ", elapsedSeconds: 1.0)
        }
        #expect(throws: OverdriveError.self) {
            try UnitConverter.energyToWatts(rawDelta: 100, unitLabel: "mJ", elapsedSeconds: 0.0)
        }
    }

    @Test("Capability registry excludes unsupported metrics and disables experimental power by default")
    func capabilityRegistryDefaults() {
        let caps = CapabilityRegistry.evaluateCapabilities(experimentalPowerEnabled: false)
        let power = caps.first { $0.id == "power.cpu_gpu.experimental" }
        #expect(power != nil)
        #expect(power?.enabledInSession == false)
        #expect(power?.availableOnHost == false)
        let liveFPS = caps.first { $0.id == "fps.live" }
        #expect(liveFPS?.interfaceType == .unsupported)
        #expect(liveFPS?.availableOnHost == false)
    }

    @Test("Structured error exit codes match contract")
    func errorExitCodes() {
        #expect(OverdriveError.invalidArgument("x").exitCode == .invalidArgument)
        #expect(OverdriveError.malformedBenchmark("x").exitCode == .invalidOrIncompleteBenchmark)
        #expect(OverdriveError.cancelled.exitCode == .interrupted)
    }
}
