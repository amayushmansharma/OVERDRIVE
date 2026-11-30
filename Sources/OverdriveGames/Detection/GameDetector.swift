import AppKit
import Foundation
import OverdriveCore
import OverdriveNativeBridge

public protocol ApplicationEnvironmentSource: Sendable {
    func runningApplications() -> [RunningProcessRecord]
    func installedApplicationPath(bundleIdentifier: String) -> String?
}

/// Headless NSWorkspace + libproc reader. Never creates any AppKit windows.
public struct NSWorkspaceEnvironmentSource: ApplicationEnvironmentSource {
    public init() {}

    public func runningApplications() -> [RunningProcessRecord] {
        let apps = NSWorkspace.shared.runningApplications
        return apps.map { app in
            let pid = app.processIdentifier
            var pathBuf = [UInt8](repeating: 0, count: Int(MAXPATHLEN))
            let pathOK = pathBuf.withUnsafeMutableBufferPointer { ptr in
                ptr.baseAddress!.withMemoryRebound(to: CChar.self, capacity: ptr.count) { cPtr in
                    od_read_process_path(pid, cPtr, ptr.count) == 0
                }
            }
            let exePath: String? = pathOK ? {
                let len = pathBuf.firstIndex(of: 0) ?? pathBuf.count
                return String(decoding: pathBuf[..<len], as: UTF8.self)
            }() : app.executableURL?.path

            var ppid: Int32 = 0
            var startSec: UInt64 = 0
            var startUsec: UInt64 = 0
            var err: Int32 = 0
            let bsdOK = od_read_process_bsdinfo(pid, &ppid, &startSec, &startUsec, &err) == 0

            return RunningProcessRecord(
                pid: pid,
                ppid: bsdOK ? ppid : nil,
                startTimeSec: bsdOK ? startSec : nil,
                startTimeUsec: bsdOK ? startUsec : nil,
                bundleIdentifier: app.bundleIdentifier,
                bundleURLPath: app.bundleURL?.path,
                executablePath: exePath,
                localizedName: app.localizedName,
                isActive: app.isActive
            )
        }
    }

    public func installedApplicationPath(bundleIdentifier: String) -> String? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)?.path
    }
}

public final class GameDetector {
    private let source: ApplicationEnvironmentSource
    private let registry: [KnownGameDefinition]
    private var previousIdentities: [String: (pid: Int32, startTimeSec: UInt64?, startTimeUsec: UInt64?)] = [:]

    public init(
        source: ApplicationEnvironmentSource = NSWorkspaceEnvironmentSource(),
        registry: [KnownGameDefinition] = GameRegistry.verifiedGames
    ) {
        self.source = source
        self.registry = registry
    }

    public func detectAll() -> [GameDetectionResult] {
        let running = source.runningApplications()
        return registry.map { game in
            detect(game: game, running: running)
        }
    }

    private func detect(game: KnownGameDefinition, running: [RunningProcessRecord]) -> GameDetectionResult {
        var installedPath: String? = nil
        for bid in game.bundleIdentifiers {
            if let p = source.installedApplicationPath(bundleIdentifier: bid) {
                installedPath = p
                break
            }
        }

        let exactMatches = running.filter { rec in
            guard let bid = rec.bundleIdentifier else { return false }
            return game.bundleIdentifiers.contains(bid) && !GameRegistry.knownLauncherBundleIDs.contains(bid)
        }

        if exactMatches.count == 1, let match = exactMatches.first {
            let exeBase = match.executablePath.map { URL(fileURLWithPath: $0).lastPathComponent }
            let exeMatches = (exeBase == game.expectedExecutableName)
            var reasons = ["bundle_identifier_match(\(match.bundleIdentifier ?? ""))"]
            if exeMatches {
                reasons.append("executable_name_match(\(game.expectedExecutableName))")
            }
            if match.startTimeSec != nil && match.startTimeUsec != nil {
                reasons.append("process_start_time_sec_usec_recorded")
            }

            var pidReused = false
            if let prev = previousIdentities[game.gameId],
               prev.pid == match.pid,
               (prev.startTimeSec != match.startTimeSec || prev.startTimeUsec != match.startTimeUsec) {
                pidReused = true
                reasons.append("pid_reused_or_relaunched")
            }
            previousIdentities[game.gameId] = (match.pid, match.startTimeSec, match.startTimeUsec)

            let finalStatus: GameDetectionStatus = pidReused ? .identityUncertain : (exeMatches ? .running : .identityUncertain)
            let finalConfidence: DetectionConfidence = pidReused ? .low : (exeMatches ? .high : .medium)
            let finalNote = pidReused
                ? "PID reuse or relaunch detected (start timestamp changed)."
                : "Process running state does not establish active 3D frame rendering."

            return GameDetectionResult(
                gameId: game.gameId,
                displayName: game.displayName,
                status: finalStatus,
                pid: match.pid,
                startTimeSec: match.startTimeSec,
                startTimeUsec: match.startTimeUsec,
                bundleIdentifier: match.bundleIdentifier,
                installedAppPath: installedPath,
                executableName: exeBase,
                detectionSource: "NSWorkspace+libproc",
                confidence: finalConfidence,
                reasons: reasons,
                note: finalNote
            )
        }

        if exactMatches.count > 1 {
            return GameDetectionResult(
                gameId: game.gameId,
                displayName: game.displayName,
                status: .identityUncertain,
                pid: exactMatches.first?.pid,
                startTimeSec: exactMatches.first?.startTimeSec,
                startTimeUsec: exactMatches.first?.startTimeUsec,
                bundleIdentifier: exactMatches.first?.bundleIdentifier,
                installedAppPath: installedPath,
                executableName: nil,
                detectionSource: "NSWorkspace+libproc",
                confidence: .low,
                reasons: ["multiple_matching_processes(\(exactMatches.count))"],
                note: "Multiple processes matched bundle identifier; identity ambiguous."
            )
        }

        let suspiciousSimilar = running.filter { rec in
            if let bid = rec.bundleIdentifier, GameRegistry.knownLauncherBundleIDs.contains(bid) { return false }
            let exeBase = rec.executablePath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? ""
            let loc = rec.localizedName ?? ""
            return exeBase.localizedCaseInsensitiveContains(game.expectedExecutableName) ||
                   loc.localizedCaseInsensitiveContains(game.displayName)
        }

        if let suspect = suspiciousSimilar.first {
            let exeBase = suspect.executablePath.map { URL(fileURLWithPath: $0).lastPathComponent }
            return GameDetectionResult(
                gameId: game.gameId,
                displayName: game.displayName,
                status: .identityUncertain,
                pid: suspect.pid,
                startTimeSec: suspect.startTimeSec,
                startTimeUsec: suspect.startTimeUsec,
                bundleIdentifier: suspect.bundleIdentifier,
                installedAppPath: installedPath,
                executableName: exeBase,
                detectionSource: "NSWorkspace+libproc",
                confidence: .low,
                reasons: ["name_similarity_without_verified_bundle_id"],
                note: "Name-only match rejected from high-confidence running status."
            )
        }

        previousIdentities.removeValue(forKey: game.gameId)

        if let inst = installedPath {
            return GameDetectionResult(
                gameId: game.gameId,
                displayName: game.displayName,
                status: .installedNotRunning,
                pid: nil,
                startTimeSec: nil,
                startTimeUsec: nil,
                bundleIdentifier: game.bundleIdentifiers.first,
                installedAppPath: inst,
                executableName: nil,
                detectionSource: "NSWorkspace",
                confidence: .high,
                reasons: ["application_bundle_installed", "no_matching_running_process"],
                note: "Game bundle is installed on disk but not currently running."
            )
        }

        return GameDetectionResult(
            gameId: game.gameId,
            displayName: game.displayName,
            status: .notRunning,
            pid: nil,
            startTimeSec: nil,
            startTimeUsec: nil,
            bundleIdentifier: game.bundleIdentifiers.first,
            installedAppPath: nil,
            executableName: nil,
            detectionSource: "NSWorkspace",
            confidence: .high,
            reasons: ["not_installed_and_not_running"],
            note: "No installation or running process found."
        )
    }
}
