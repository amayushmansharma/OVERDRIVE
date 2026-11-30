import Foundation
import OverdriveCore

public struct EnergyChannelReading: Sendable, Equatable {
    public let name: String
    public let unitLabel: String
    public let rawDelta: Int64
    public let isValid: Bool

    public init(name: String, unitLabel: String, rawDelta: Int64, isValid: Bool) {
        self.name = name
        self.unitLabel = unitLabel
        self.rawDelta = rawDelta
        self.isValid = isValid
    }
}

public struct EnergyDeltaSample: Sendable, Equatable {
    public let elapsedSeconds: Double
    public let channels: [EnergyChannelReading]

    public init(elapsedSeconds: Double, channels: [EnergyChannelReading]) {
        self.elapsedSeconds = elapsedSeconds
        self.channels = channels
    }
}

public struct IOReportSubscriptionInfo: Sendable, Equatable {
    public let providerVersion: String
    public let subscribedChannelCount: Int
    public let channelSignature: String

    public init(providerVersion: String, subscribedChannelCount: Int, channelSignature: String) {
        self.providerVersion = providerVersion
        self.subscribedChannelCount = subscribedChannelCount
        self.channelSignature = channelSignature
    }
}

public protocol IOReportDataSource: Sendable {
    var subscriptionInfo: IOReportSubscriptionInfo? { get }
    func open() throws
    func sampleEnergyDelta() throws -> EnergyDeltaSample
    func close()
}

public extension IOReportDataSource {
    var subscriptionInfo: IOReportSubscriptionInfo? { nil }
}
