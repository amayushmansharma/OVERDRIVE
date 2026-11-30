import Testing
import Foundation
@testable import OverdrivePower
@testable import OverdriveCore

private final class MockIOReportSource: IOReportDataSource, @unchecked Sendable {
    var openError: Error?
    var samples: [Result<EnergyDeltaSample, Error>] = []
    var closedCount = 0

    func open() throws {
        if let e = openError { throw e }
    }
    func sampleEnergyDelta() throws -> EnergyDeltaSample {
        try samples.removeFirst().get()
    }
    func close() {
        closedCount += 1
    }
}

@Suite("OverdrivePower Tests")
struct OverdrivePowerTests {
    @Test("Extracts valid mJ and nJ channels without double-counting")
    func validConversionAndNoDoubleCount() {
        let sample = EnergyDeltaSample(
            elapsedSeconds: 1.0,
            channels: [
                EnergyChannelReading(name: "ECPU", unitLabel: "mJ", rawDelta: 100, isValid: true),
                EnergyChannelReading(name: "PCPU", unitLabel: "mJ", rawDelta: 200, isValid: true),
                EnergyChannelReading(name: "CPU Energy", unitLabel: "mJ", rawDelta: 300, isValid: true),
                EnergyChannelReading(name: "GPU", unitLabel: "mJ", rawDelta: 500, isValid: true),
                EnergyChannelReading(name: "GPU Energy", unitLabel: "nJ", rawDelta: 500_000_000, isValid: true)
            ]
        )
        let (cpu, gpu) = IOReportEnergyMath.extractCPUAndGPUWatts(from: sample)
        #expect((try? cpu.get()) == 0.3)
        #expect((try? gpu.get()) == 0.5) // Uses GPU Energy (nJ), does NOT add GPU (mJ)
    }

    @Test("Rejects INT64_MIN sentinel, unknown units, duplicate channels, and missing channels")
    func rejectsSentinelsAndBadUnits() {
        let badSample = EnergyDeltaSample(
            elapsedSeconds: 1.0,
            channels: [
                EnergyChannelReading(name: "CPU Energy", unitLabel: "mJ", rawDelta: Int64.min, isValid: false),
                EnergyChannelReading(name: "GPU Energy", unitLabel: "bogus", rawDelta: 100, isValid: true)
            ]
        )
        let (cpu, gpu) = IOReportEnergyMath.extractCPUAndGPUWatts(from: badSample)
        if case .success = cpu { Issue.record("Expected sentinel failure") }
        if case .success = gpu { Issue.record("Expected unknown unit failure") }

        let dupSample = EnergyDeltaSample(
            elapsedSeconds: 1.0,
            channels: [
                EnergyChannelReading(name: "CPU Energy", unitLabel: "mJ", rawDelta: 10, isValid: true),
                EnergyChannelReading(name: "CPU Energy", unitLabel: "mJ", rawDelta: 10, isValid: true)
            ]
        )
        let (dupCPU, missingGPU) = IOReportEnergyMath.extractCPUAndGPUWatts(from: dupSample)
        if case .success = dupCPU { Issue.record("Expected duplicate channel failure") }
        if case .success = missingGPU { Issue.record("Expected missing GPU failure") }
    }

    @Test("Provider handles missing native library gracefully and releases resources on shutdown")
    func providerLifecycleAndFailure() async {
        let failingMock = MockIOReportSource()
        failingMock.openError = OverdriveError.unsupportedCapability("dlopen failed")
        let provider = ExperimentalPowerProvider(dataSource: failingMock, hostModel: "Mac17,2")
        let res = await provider.sample(timestampNs: 1000)
        #expect(res.metrics.first?.availability == .unsupported)

        let okMock = MockIOReportSource()
        okMock.samples = [.success(EnergyDeltaSample(elapsedSeconds: 1.0, channels: [
            EnergyChannelReading(name: "CPU Energy", unitLabel: "mJ", rawDelta: 250, isValid: true),
            EnergyChannelReading(name: "GPU Energy", unitLabel: "nJ", rawDelta: 100_000_000, isValid: true)
        ]))]
        let okProvider = ExperimentalPowerProvider(
            dataSource: okMock,
            hostModel: "Mac17,2",
            osVersion: OperatingSystemVersion(majorVersion: 26, minorVersion: 7, patchVersion: 2)
        )
        let okRes = await okProvider.sample(timestampNs: 2000)
        #expect(okRes.metrics.first?.availability == .experimental)
        #expect(okRes.metrics.first?.validationStatus == .referenceCrossValidatedAtIdle)
        await okProvider.shutdown()
        #expect(okMock.closedCount == 1)

        // Different OS version or OS build must downgrade validationStatus even on Mac17,2
        let wrongOSMock = MockIOReportSource()
        wrongOSMock.samples = [
            .success(EnergyDeltaSample(elapsedSeconds: 1.0, channels: [
                EnergyChannelReading(name: "CPU Energy", unitLabel: "mJ", rawDelta: 250, isValid: true),
                EnergyChannelReading(name: "GPU Energy", unitLabel: "nJ", rawDelta: 100_000_000, isValid: true)
            ])),
            .success(EnergyDeltaSample(elapsedSeconds: 1.0, channels: [
                EnergyChannelReading(name: "CPU Energy", unitLabel: "mJ", rawDelta: 250, isValid: true),
                EnergyChannelReading(name: "GPU Energy", unitLabel: "nJ", rawDelta: 100_000_000, isValid: true)
            ]))
        ]
        let wrongOSProvider = ExperimentalPowerProvider(
            dataSource: wrongOSMock,
            hostModel: "Mac17,2",
            osVersion: OperatingSystemVersion(majorVersion: 26, minorVersion: 8, patchVersion: 0),
            osBuild: "25G332"
        )
        let wrongOSRes = await wrongOSProvider.sample(timestampNs: 3000)
        #expect(wrongOSRes.metrics.first?.validationStatus == .experimentalUnvalidated)

        let wrongBuildProvider = ExperimentalPowerProvider(
            dataSource: wrongOSMock,
            hostModel: "Mac17,2",
            osVersion: OperatingSystemVersion(majorVersion: 26, minorVersion: 7, patchVersion: 2),
            osBuild: "25G999"
        )
        let wrongBuildRes = await wrongBuildProvider.sample(timestampNs: 4000)
        #expect(wrongBuildRes.metrics.first?.validationStatus == .experimentalUnvalidated)
    }

    @Test("Channel signature verification downgrades unexpected subscription sets")
    func channelSignatureVerification() async {
        final class SigMockSource: IOReportDataSource, @unchecked Sendable {
            var subscriptionInfo: IOReportSubscriptionInfo?
            var sample: EnergyDeltaSample
            init(sig: IOReportSubscriptionInfo, sample: EnergyDeltaSample) {
                self.subscriptionInfo = sig
                self.sample = sample
            }
            func open() throws {}
            func sampleEnergyDelta() throws -> EnergyDeltaSample { sample }
            func close() {}
        }

        let validSample = EnergyDeltaSample(elapsedSeconds: 1.0, channels: [
            EnergyChannelReading(name: "CPU Energy", unitLabel: "mJ", rawDelta: 200, isValid: true),
            EnergyChannelReading(name: "GPU Energy", unitLabel: "nJ", rawDelta: 100_000_000, isValid: true)
        ])
        let badSigSource = SigMockSource(
            sig: IOReportSubscriptionInfo(providerVersion: "test", subscribedChannelCount: 169, channelSignature: "ECPU(mJ),PCPU(mJ)"),
            sample: validSample
        )
        let badProvider = ExperimentalPowerProvider(
            dataSource: badSigSource,
            hostModel: "Mac17,2",
            osVersion: OperatingSystemVersion(majorVersion: 26, minorVersion: 7, patchVersion: 2),
            osBuild: "25G332"
        )
        let res = await badProvider.sample(timestampNs: 5000)
        #expect(res.metrics.first?.validationStatus == .experimentalUnvalidated)
        #expect(res.statusDescription.contains("experimental_unverified_signature"))
    }

    @Test("Live native IOReport uses filtered subscription (2 channels) and succeeds cleanly")
    func liveNativeIOReportLifecycle() async throws {
        let native = NativeIOReportDataSource()
        try native.open()
        let info = native.subscriptionInfo
        #expect(info != nil)
        #expect((info?.subscribedChannelCount ?? 0) >= 2 && (info?.subscribedChannelCount ?? 0) <= 4)
        #expect(info.map { IOReportEnergyMath.isExpectedChannelSignature($0) } == true)
        try await Task.sleep(nanoseconds: 250_000_000)
        let sample = try native.sampleEnergyDelta()
        #expect(sample.elapsedSeconds > 0.2)
        #expect(sample.channels.count <= 4)
        #expect(sample.channels.contains(where: { $0.name == "CPU Energy" }))
        native.close()
    }
}
