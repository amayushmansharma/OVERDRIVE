import Foundation
import OverdriveCore

public protocol ThermalStateSource: Sendable {
    func readThermalState() -> ProcessInfo.ThermalState
    func isLowPowerModeEnabled() -> Bool
}

public struct ProcessInfoThermalSource: ThermalStateSource {
    public init() {}

    public func readThermalState() -> ProcessInfo.ThermalState {
        ProcessInfo.processInfo.thermalState
    }

    public func isLowPowerModeEnabled() -> Bool {
        ProcessInfo.processInfo.isLowPowerModeEnabled
    }
}

public struct ThermalTelemetryProvider: Sendable {
    private let source: ThermalStateSource

    public init(source: ThermalStateSource = ProcessInfoThermalSource()) {
        self.source = source
    }

    public static func mapThermalState(_ state: ProcessInfo.ThermalState) -> (label: String, known: Bool) {
        switch state {
        case .nominal: return ("nominal", true)
        case .fair: return ("fair", true)
        case .serious: return ("serious", true)
        case .critical: return ("critical", true)
        @unknown default: return ("unknown", false)
        }
    }

    public func sample(timestampNs: UInt64) -> [MetricSample] {
        let mapped = Self.mapThermalState(source.readThermalState())
        let lpm = source.isLowPowerModeEnabled()

        let thermalSample: MetricSample = mapped.known
            ? MetricSample(
                metric: "thermal.state",
                value: .string(mapped.label),
                unit: .categoricalState,
                availability: .available,
                source: "Foundation.ProcessInfo.thermalState",
                timestampMonotonicNs: timestampNs,
                validationStatus: .verifiedPublicAPI
            )
            : MetricSample.unavailable(
                metric: "thermal.state",
                unit: .categoricalState,
                availability: .unsupported,
                source: "Foundation.ProcessInfo.thermalState",
                timestampMonotonicNs: timestampNs,
                reason: "unknown_future_thermal_state_enum"
            )

        let lpmSample = MetricSample(
            metric: "power.low_power_mode",
            value: .boolean(lpm),
            unit: .categoricalState,
            availability: .available,
            source: "Foundation.ProcessInfo.isLowPowerModeEnabled",
            timestampMonotonicNs: timestampNs,
            validationStatus: .verifiedPublicAPI
        )

        return [thermalSample, lpmSample]
    }
}
