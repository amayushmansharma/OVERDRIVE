import Foundation

public struct RunningProcessRecord: Sendable, Equatable {
    public let pid: Int32
    public let ppid: Int32?
    public let startTimeSec: UInt64?
    public let startTimeUsec: UInt64?
    public let bundleIdentifier: String?
    public let bundleURLPath: String?
    public let executablePath: String?
    public let localizedName: String?
    public let isActive: Bool

    public init(
        pid: Int32,
        ppid: Int32?,
        startTimeSec: UInt64?,
        startTimeUsec: UInt64? = nil,
        bundleIdentifier: String?,
        bundleURLPath: String?,
        executablePath: String?,
        localizedName: String?,
        isActive: Bool
    ) {
        self.pid = pid
        self.ppid = ppid
        self.startTimeSec = startTimeSec
        self.startTimeUsec = startTimeUsec
        self.bundleIdentifier = bundleIdentifier
        self.bundleURLPath = bundleURLPath
        self.executablePath = executablePath
        self.localizedName = localizedName
        self.isActive = isActive
    }
}

public enum GameDetectionStatus: String, Codable, Sendable, Equatable {
    case running = "running"
    case notRunning = "not_running"
    case installedNotRunning = "installed_not_running"
    case identityUncertain = "identity_uncertain"
    case unsupported = "unsupported"
    case permissionRestricted = "permission_restricted"
}

public enum DetectionConfidence: String, Codable, Sendable, Equatable {
    case high = "high"
    case medium = "medium"
    case low = "low"
    case none = "none"
}

public struct GameDetectionResult: Codable, Sendable, Equatable {
    public let gameId: String
    public let displayName: String
    public let status: GameDetectionStatus
    public let pid: Int32?
    public let startTimeSec: UInt64?
    public let startTimeUsec: UInt64?
    public let bundleIdentifier: String?
    public let installedAppPath: String?
    public let executableName: String?
    public let detectionSource: String
    public let confidence: DetectionConfidence
    public let reasons: [String]
    public let note: String

    enum CodingKeys: String, CodingKey {
        case gameId = "game_id"
        case displayName = "display_name"
        case status
        case pid
        case startTimeSec = "start_time_sec"
        case startTimeUsec = "start_time_usec"
        case bundleIdentifier = "bundle_identifier"
        case installedAppPath = "installed_app_path"
        case executableName = "executable_name"
        case detectionSource = "detection_source"
        case confidence
        case reasons
        case note
    }
}
