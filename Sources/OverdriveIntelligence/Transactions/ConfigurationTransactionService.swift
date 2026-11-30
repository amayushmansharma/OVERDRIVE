import CommonCrypto
import Darwin
import Foundation
import OverdriveBenchmark
import OverdriveCore
import OverdriveGames
import OverdrivePersistence

public struct ConfigSettingDiff: Codable, Sendable, Equatable {
    public let groupName: String
    public let optionName: String
    public let baselineValue: ConfigSettingValue
    public let candidateValue: ConfigSettingValue

    public init(groupName: String, optionName: String, baselineValue: ConfigSettingValue, candidateValue: ConfigSettingValue) {
        self.groupName = groupName
        self.optionName = optionName
        self.baselineValue = baselineValue
        self.candidateValue = candidateValue
    }
}

public enum TransactionResultStatus: String, Codable, Sendable, Equatable {
    case planned = "planned"
    case appliedVerified = "applied_verified"
    case restoredVerified = "restored_verified"
    case conflictDetected = "conflict_detected"
    case failedClosed = "failed_closed"
}

public struct ConfigurationTransactionOutcome: Codable, Sendable, Equatable {
    public let transaction: PersistedOptimizationTransaction
    public let backup: PersistedConfigurationBackup?
    public let status: TransactionResultStatus
    public let message: String
    public let diffs: [ConfigSettingDiff]

    public init(
        transaction: PersistedOptimizationTransaction,
        backup: PersistedConfigurationBackup? = nil,
        status: TransactionResultStatus,
        message: String,
        diffs: [ConfigSettingDiff] = []
    ) {
        self.transaction = transaction
        self.backup = backup
        self.status = status
        self.message = message
        self.diffs = diffs
    }
}

public protocol GameRunningStateChecking: Sendable {
    func isGameClosed(game: UniversalGameIdentity) -> Bool
}

public struct DiscoveryGameRunningChecker: GameRunningStateChecking {
    private let discoveryService: UniversalGameDiscoveryService

    public init(discoveryService: UniversalGameDiscoveryService) {
        self.discoveryService = discoveryService
    }

    public func isGameClosed(game: UniversalGameIdentity) -> Bool {
        let snap = discoveryService.discoverAll()
        for entry in snap.games where entry.gameId == game.gameId || (game.bundleIdentifier != nil && entry.bundleIdentifier == game.bundleIdentifier) {
            if entry.runningStatus == .running || entry.runningStatus == .identityUncertain {
                return false
            }
        }
        return true
    }
}

/// Safe, reversible, journal-backed configuration transaction & crash recovery service (§18–§21).
/// Strictly separates planning from execution, rejects symlinks and unauthorized paths, enforces game closure,
/// checks concurrent modifications & external edits before restoring, and persists backups + recovery state.
public actor ConfigurationTransactionService {
    private let repository: OverdriveRepository
    private let adapters: GameAdapterRegistry
    private let runningChecker: GameRunningStateChecking
    private let backupsDirectory: URL
    private let authorizedPathRoots: [String]
    private let maxConfigBytes: Int64

    public init(
        repository: OverdriveRepository,
        adapters: GameAdapterRegistry,
        runningChecker: GameRunningStateChecking,
        backupsDirectory: URL,
        authorizedPathRoots: [String] = [],
        maxConfigBytes: Int64 = 16 * 1024 * 1024
    ) {
        self.repository = repository
        self.adapters = adapters
        self.runningChecker = runningChecker
        self.backupsDirectory = backupsDirectory
        self.authorizedPathRoots = authorizedPathRoots.map { Self.canonicalizeParentAndName($0) }
        self.maxConfigBytes = maxConfigBytes
    }

    // MARK: - Planning (Pure Read-Only — Never Writes Config Files)

    public func planTransaction(
        for game: UniversalGameIdentity,
        configPath: String,
        updates: [ConfigSettingUpdate]
    ) async throws -> ConfigurationTransactionOutcome {
        let adapter = adapters.adapter(for: game)
        guard adapter.supportedCapabilities.adapterConfigWrite else {
            throw OverdriveError.unsupportedCapability("Configuration writes are unsupported for \(game.displayName)")
        }

        try verifyAuthorizedRegularFile(atPath: configPath)
        let (rawText, metaPre) = try FileStabilityChecker.readStableUTF8(atPath: configPath, maxBytes: maxConfigBytes)
        let preSnapshot = try adapter.readConfigSnapshot(atPath: configPath)
        try adapter.validateUpdates(updates, against: preSnapshot)

        let updatedText = try adapter.renderUpdatedConfiguration(rawText: rawText, updates: updates)
        let tempInspectPath = NSTemporaryDirectory() + "od_plan_\(UUID().uuidString).json"
        defer { try? FileManager.default.removeItem(atPath: tempInspectPath) }
        try updatedText.write(toFile: tempInspectPath, atomically: true, encoding: .utf8)
        let postPreview = try adapter.readConfigSnapshot(atPath: tempInspectPath)

        let diffs = computeDiffs(pre: preSnapshot, post: postPreview)
        let now = OverdriveClock.wallClockISO8601()
        let tx = PersistedOptimizationTransaction(
            transactionId: "tx_\(UUID().uuidString.lowercased())",
            gameId: game.gameId,
            adapterId: adapter.adapterId,
            configPath: configPath,
            originalFileInode: metaPre.inode,
            originalSHA256: preSnapshot.rawFileSHA256,
            originalSettingsJSON: try SafeJSON.encodeLine(preSnapshot.optionsByGroup),
            proposedSettingsJSON: try SafeJSON.encodeLine(postPreview.optionsByGroup),
            exactDiffJSON: try SafeJSON.encodeLine(diffs),
            approvalState: .pendingApproval,
            transactionState: .planned,
            verificationDetail: "Planned cleanly; target file unmodified.",
            createdAtUTC: now,
            updatedAtUTC: now
        )
        try await repository.saveTransaction(tx)

        return ConfigurationTransactionOutcome(
            transaction: tx,
            backup: nil,
            status: .planned,
            message: "Planned \(diffs.count) config change(s); awaiting explicit user approval.",
            diffs: diffs
        )
    }

    // MARK: - Execution (Requires Explicit Approval + All §19 Safety Checks)

    public func applyTransaction(
        transactionId: String,
        for game: UniversalGameIdentity,
        userApproved: Bool
    ) async throws -> ConfigurationTransactionOutcome {
        guard var tx = try await repository.loadTransaction(transactionId: transactionId) else {
            throw OverdriveError.invalidArgument("Unknown transaction ID: \(transactionId)")
        }
        guard tx.transactionState == .planned else {
            throw OverdriveError.invalidArgument("Transaction \(transactionId) is in state \(tx.transactionState.rawValue), expected planned")
        }
        guard userApproved else {
            tx.approvalState = .rejected
            tx.transactionState = .failedClosed
            tx.verificationDetail = "User approval denied."
            tx.updatedAtUTC = OverdriveClock.wallClockISO8601()
            try await repository.saveTransaction(tx)
            return ConfigurationTransactionOutcome(transaction: tx, status: .failedClosed, message: "Rejected: user approval required.")
        }

        let adapter = adapters.adapter(withId: tx.adapterId)
        guard adapter.supportedCapabilities.adapterConfigWrite else {
            return try await failClosed(&tx, detail: "Adapter \(tx.adapterId) does not support config writes")
        }

        // 1. Confirm game is closed
        guard runningChecker.isGameClosed(game: game) else {
            return try await failClosed(&tx, detail: "Refused apply: target game appears running or uncertain.")
        }

        // 2. Verify path authorization, no symlinks, and exact pre-image identity (inode + SHA-256)
        do {
            try verifyAuthorizedRegularFile(atPath: tx.configPath)
        } catch {
            return try await failClosed(&tx, detail: "Path/symlink validation failed: \(error.localizedDescription)")
        }

        let (currentRawText, currentMeta) = try FileStabilityChecker.readStableUTF8(atPath: tx.configPath, maxBytes: maxConfigBytes)
        let currentSHA = sha256Hex(Data(currentRawText.utf8))
        guard currentMeta.inode == tx.originalFileInode && currentSHA == tx.originalSHA256 else {
            return try await failClosed(
                &tx,
                detail: "Concurrent modification detected before apply (expected inode=\(tx.originalFileInode)/sha=\(tx.originalSHA256), got inode=\(currentMeta.inode)/sha=\(currentSHA))"
            )
        }

        // Capture POSIX permissions mode to preserve cleanly
        let origMode = try readFilePermissionsMode(atPath: tx.configPath)

        // Transition journal BEFORE write
        tx.approvalState = .approved
        tx.transactionState = .applying
        tx.updatedAtUTC = OverdriveClock.wallClockISO8601()
        try await repository.saveTransaction(tx)

        // 3. Reconstruct updates from planned diffs and re-validate
        let expectedDiffs = try decodeDiffs(tx.exactDiffJSON)
        let updates = expectedDiffs.map {
            ConfigSettingUpdate(groupName: $0.groupName, optionName: $0.optionName, newValue: $0.candidateValue)
        }
        let preSnapshot = try adapter.readConfigSnapshot(atPath: tx.configPath)
        try adapter.validateUpdates(updates, against: preSnapshot)
        let updatedText = try adapter.renderUpdatedConfiguration(rawText: currentRawText, updates: updates)

        // 4. Create verified backup before touching target
        try FileManager.default.createDirectory(at: backupsDirectory, withIntermediateDirectories: true)
        let backupId = "bak_\(UUID().uuidString.lowercased())"
        let backupPath = backupsDirectory.appendingPathComponent("\(backupId)_\(tx.gameId).json").path
        try atomicWriteVerified(bytes: Data(currentRawText.utf8), toPath: backupPath, permissionsMode: 0o600)
        let backupVerifyData = try Data(contentsOf: URL(fileURLWithPath: backupPath))
        let backupSHA = sha256Hex(backupVerifyData)
        guard backupSHA == tx.originalSHA256 else {
            return try await failClosed(&tx, detail: "Backup verification checksum mismatch")
        }

        let backup = PersistedConfigurationBackup(
            backupId: backupId,
            transactionId: tx.transactionId,
            gameId: tx.gameId,
            configPath: tx.configPath,
            originalSHA256: tx.originalSHA256,
            originalInode: tx.originalFileInode,
            originalPermissionsMode: origMode,
            backupFilePath: backupPath,
            backupSHA256: backupSHA,
            createdAtUTC: OverdriveClock.wallClockISO8601()
        )
        try await repository.saveBackup(backup)
        tx.backupId = backupId
        try await repository.saveTransaction(tx)

        // 5. Atomic safe write to target path preserving POSIX permissions
        try atomicWriteVerified(bytes: Data(updatedText.utf8), toPath: tx.configPath, permissionsMode: origMode)

        // 6. Post-write verification & unrelated-settings check
        let (postRawText, postMeta) = try FileStabilityChecker.readStableUTF8(atPath: tx.configPath, maxBytes: maxConfigBytes)
        let postSHA = sha256Hex(Data(postRawText.utf8))
        let postSnap = try adapter.readConfigSnapshot(atPath: tx.configPath)
        let actualDiffs = computeDiffs(pre: preSnapshot, post: postSnap)

        guard Set(actualDiffs.map { "\($0.groupName)/\($0.optionName)" }) == Set(expectedDiffs.map { "\($0.groupName)/\($0.optionName)" }) else {
            // Rollback automatically from backup if unexpected option mutated
            try? atomicWriteVerified(bytes: Data(currentRawText.utf8), toPath: tx.configPath, permissionsMode: origMode)
            return try await failClosed(&tx, detail: "Post-write diff verification detected unrelated option modification; rolled back from backup")
        }

        tx.resultingSHA256 = postSHA
        tx.resultingInode = postMeta.inode
        tx.transactionState = .appliedVerified
        tx.verificationDetail = "Applied and verified \(actualDiffs.count) option(s); unrelated settings preserved."
        tx.updatedAtUTC = OverdriveClock.wallClockISO8601()
        try await repository.saveTransaction(tx)

        return ConfigurationTransactionOutcome(
            transaction: tx,
            backup: backup,
            status: .appliedVerified,
            message: "Configuration transaction applied and verified.",
            diffs: actualDiffs
        )
    }

    // MARK: - Restoration & Conflict Detection (§20)

    public func restoreTransaction(
        transactionId: String,
        for game: UniversalGameIdentity,
        forceOverwriteExternalEdits: Bool = false
    ) async throws -> ConfigurationTransactionOutcome {
        guard var tx = try await repository.loadTransaction(transactionId: transactionId) else {
            throw OverdriveError.invalidArgument("Unknown transaction ID: \(transactionId)")
        }
        guard runningChecker.isGameClosed(game: game) else {
            return ConfigurationTransactionOutcome(
                transaction: tx,
                status: .failedClosed,
                message: "Cannot restore while \(game.displayName) is running."
            )
        }
        guard let backupId = tx.backupId,
              let backup = try await repository.loadBackup(backupId: backupId) else {
            tx.transactionState = .recoveryRequired
            tx.verificationDetail = "Missing backup metadata for restoration."
            tx.updatedAtUTC = OverdriveClock.wallClockISO8601()
            try await repository.saveTransaction(tx)
            return ConfigurationTransactionOutcome(transaction: tx, status: .failedClosed, message: "Missing backup record.")
        }

        // Verify backup integrity (O_NOFOLLOW + SHA-256)
        let (backupRaw, _) = try FileStabilityChecker.readStableUTF8(atPath: backup.backupFilePath, maxBytes: maxConfigBytes)
        let backupData = Data(backupRaw.utf8)
        guard sha256Hex(backupData) == backup.backupSHA256 && backup.backupSHA256 == tx.originalSHA256 else {
            tx.transactionState = .recoveryRequired
            tx.restorationStatus = "backup_corrupted"
            tx.verificationDetail = "Backup checksum mismatch at \(backup.backupFilePath); refusing corrupted restore."
            tx.updatedAtUTC = OverdriveClock.wallClockISO8601()
            try await repository.saveTransaction(tx)
            return ConfigurationTransactionOutcome(transaction: tx, backup: backup, status: .failedClosed, message: "Backup file corrupted.")
        }

        // Check authorized target path + missing file / external edits
        try verifyAuthorizedTargetParent(forPath: tx.configPath)
        let fileExists = FileManager.default.fileExists(atPath: tx.configPath)

        if !fileExists && !forceOverwriteExternalEdits {
            tx.transactionState = .conflictDetected
            tx.restorationStatus = "missing_target_file"
            tx.verificationDetail = "Target configuration file missing at \(tx.configPath); confirmation required to recreate from backup."
            tx.updatedAtUTC = OverdriveClock.wallClockISO8601()
            try await repository.saveTransaction(tx)
            return ConfigurationTransactionOutcome(
                transaction: tx,
                backup: backup,
                status: .conflictDetected,
                message: "Target configuration file missing; pass explicit confirmation to restore."
            )
        }

        if fileExists {
            try verifyAuthorizedRegularFile(atPath: tx.configPath)
            let (liveRaw, _) = try FileStabilityChecker.readStableUTF8(atPath: tx.configPath, maxBytes: maxConfigBytes)
            let liveSHA = sha256Hex(Data(liveRaw.utf8))

            // Idempotent repeat restore when already at original SHA
            if liveSHA == tx.originalSHA256 {
                tx.transactionState = .restoredVerified
                tx.restorationStatus = "already_restored"
                tx.verificationDetail = "Configuration already matches original baseline SHA-256."
                tx.updatedAtUTC = OverdriveClock.wallClockISO8601()
                try await repository.saveTransaction(tx)
                let rec = PersistedRestorationRecord(
                    restorationId: "rst_\(UUID().uuidString.lowercased())",
                    transactionId: tx.transactionId,
                    backupId: backup.backupId,
                    status: "already_restored",
                    detail: "Repeated restore verified idempotently.",
                    verifiedSHA256: liveSHA,
                    createdAtUTC: OverdriveClock.wallClockISO8601()
                )
                try await repository.saveRestorationRecord(rec)
                return ConfigurationTransactionOutcome(transaction: tx, backup: backup, status: .restoredVerified, message: "Already matches original configuration.")
            }

            // Detect external user/game modifications made after optimization
            if let expectedPostSHA = tx.resultingSHA256, liveSHA != expectedPostSHA && !forceOverwriteExternalEdits {
                tx.transactionState = .conflictDetected
                tx.restorationStatus = "external_modification_conflict"
                tx.verificationDetail = "Configuration modified externally after optimization (live sha=\(liveSHA) != expected post-apply sha=\(expectedPostSHA))."
                tx.updatedAtUTC = OverdriveClock.wallClockISO8601()
                try await repository.saveTransaction(tx)
                return ConfigurationTransactionOutcome(
                    transaction: tx,
                    backup: backup,
                    status: .conflictDetected,
                    message: "External modification conflict detected; manual user decision required before overwriting."
                )
            }
        }

        tx.transactionState = .restoring
        tx.updatedAtUTC = OverdriveClock.wallClockISO8601()
        try await repository.saveTransaction(tx)

        try atomicWriteVerified(bytes: backupData, toPath: tx.configPath, permissionsMode: backup.originalPermissionsMode)
        let (restoredRaw, _) = try FileStabilityChecker.readStableUTF8(atPath: tx.configPath, maxBytes: maxConfigBytes)
        let restoredSHA = sha256Hex(Data(restoredRaw.utf8))
        guard restoredSHA == tx.originalSHA256 else {
            return try await failClosed(&tx, detail: "Post-restore checksum mismatch")
        }

        tx.transactionState = .restoredVerified
        tx.restorationStatus = "restored_verified"
        tx.verificationDetail = "Restored from backup and verified exact original SHA-256."
        tx.updatedAtUTC = OverdriveClock.wallClockISO8601()
        try await repository.saveTransaction(tx)

        let rec = PersistedRestorationRecord(
            restorationId: "rst_\(UUID().uuidString.lowercased())",
            transactionId: tx.transactionId,
            backupId: backup.backupId,
            status: "restored_verified",
            detail: "Verified original SHA-256 \(restoredSHA)",
            verifiedSHA256: restoredSHA,
            createdAtUTC: OverdriveClock.wallClockISO8601()
        )
        try await repository.saveRestorationRecord(rec)

        return ConfigurationTransactionOutcome(
            transaction: tx,
            backup: backup,
            status: .restoredVerified,
            message: "Original configuration restored and verified."
        )
    }

    public func recoverInterruptedTransactions() async throws -> [PersistedOptimizationTransaction] {
        let interrupted = try await repository.loadInterruptedTransactions()
        var recovered: [PersistedOptimizationTransaction] = []
        for var tx in interrupted {
            if let liveData = try? FileStabilityChecker.readStableUTF8(atPath: tx.configPath, maxBytes: maxConfigBytes) {
                let liveSHA = sha256Hex(Data(liveData.text.utf8))
                if liveSHA == tx.originalSHA256 && tx.transactionState == .restoring {
                    tx.transactionState = .restoredVerified
                    tx.restorationStatus = "recovered_after_interrupt"
                    tx.verificationDetail = "Recovered after crash during restore; target verified at original SHA-256."
                } else if let resSHA = tx.resultingSHA256, liveSHA == resSHA {
                    tx.transactionState = .appliedVerified
                    tx.verificationDetail = "Recovered after crash; target verified at applied SHA-256."
                } else if liveSHA == tx.originalSHA256 && tx.transactionState == .applying {
                    tx.transactionState = .failedClosed
                    tx.verificationDetail = "Interrupted before target write; original configuration intact."
                } else {
                    tx.transactionState = .recoveryRequired
                    tx.verificationDetail = "Interrupted mid-transaction with divergent live hash (\(liveSHA)); inspect backup \(tx.backupId ?? "none")."
                }
            } else {
                tx.transactionState = .recoveryRequired
                tx.verificationDetail = "Interrupted transaction with unreadable or missing target configuration."
            }
            tx.updatedAtUTC = OverdriveClock.wallClockISO8601()
            try await repository.saveTransaction(tx)
            recovered.append(tx)
        }
        return recovered
    }

    // MARK: - Path Security & Atomic File I/O

    private func verifyAuthorizedRegularFile(atPath path: String) throws {
        try verifyAuthorizedTargetParent(forPath: path)
        _ = try FileStabilityChecker.statRegularPath(atPath: path)
    }

    private func verifyAuthorizedTargetParent(forPath path: String) throws {
        guard !authorizedPathRoots.isEmpty else {
            throw OverdriveError.permissionDenied("Configuration writes are disabled: no authorized config root configured for \(path)")
        }
        let canonTarget = Self.canonicalizeParentAndName(path)
        let allowed = authorizedPathRoots.contains { root in
            canonTarget == root || canonTarget.hasPrefix(root + "/")
        }
        guard allowed else {
            throw OverdriveError.permissionDenied("Unauthorized configuration path outside allowed roots: \(path)")
        }
        let parentDir = URL(fileURLWithPath: path).deletingLastPathComponent().path
        var st = stat()
        guard lstat(parentDir, &st) == 0 else {
            throw OverdriveError.permissionDenied("Missing or unreadable parent directory for \(path)")
        }
        if (st.st_mode & S_IFMT) == S_IFLNK {
            throw OverdriveError.permissionDenied("Refusing symlinked parent directory: \(parentDir)")
        }
    }

    private func readFilePermissionsMode(atPath path: String) throws -> Int32 {
        var st = stat()
        guard lstat(path, &st) == 0 else {
            throw OverdriveError.permissionDenied("Unable to inspect file permissions at \(path)")
        }
        return Int32(st.st_mode & 0o777)
    }

    private func atomicWriteVerified(bytes: Data, toPath path: String, permissionsMode: Int32) throws {
        let dirURL = URL(fileURLWithPath: path).deletingLastPathComponent()
        let tmpPath = dirURL.appendingPathComponent(".od_tmp_\(UUID().uuidString)").path
        let fd = Darwin.open(tmpPath, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(permissionsMode))
        guard fd >= 0 else {
            throw OverdriveError.permissionDenied("Failed creating temp file at \(tmpPath) (errno=\(errno))")
        }
        var closed = false
        defer {
            if !closed { Darwin.close(fd) }
            if FileManager.default.fileExists(atPath: tmpPath) {
                try? FileManager.default.removeItem(atPath: tmpPath)
            }
        }

        try bytes.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var offset = 0
            while offset < raw.count {
                let n = Darwin.write(fd, base.advanced(by: offset), raw.count - offset)
                if n < 0 {
                    if errno == EINTR { continue }
                    throw OverdriveError.permissionDenied("Write failed on \(tmpPath) (errno=\(errno))")
                }
                offset += n
            }
        }
        _ = Darwin.fchmod(fd, mode_t(permissionsMode))
        _ = Darwin.fsync(fd)
        Darwin.close(fd)
        closed = true

        guard Darwin.rename(tmpPath, path) == 0 else {
            throw OverdriveError.permissionDenied("Atomic rename failed \(tmpPath) -> \(path) (errno=\(errno))")
        }
    }

    private func failClosed(_ tx: inout PersistedOptimizationTransaction, detail: String) async throws -> ConfigurationTransactionOutcome {
        tx.transactionState = .failedClosed
        tx.verificationDetail = detail
        tx.updatedAtUTC = OverdriveClock.wallClockISO8601()
        try await repository.saveTransaction(tx)
        return ConfigurationTransactionOutcome(transaction: tx, status: .failedClosed, message: detail)
    }

    private func computeDiffs(pre: AdapterConfigSnapshot, post: AdapterConfigSnapshot) -> [ConfigSettingDiff] {
        var diffs: [ConfigSettingDiff] = []
        let allGroups = Set(pre.optionsByGroup.keys).union(post.optionsByGroup.keys).sorted()
        for g in allGroups {
            let preMap = Dictionary(uniqueKeysWithValues: (pre.optionsByGroup[g] ?? []).map { ($0.name, $0) })
            let postMap = Dictionary(uniqueKeysWithValues: (post.optionsByGroup[g] ?? []).map { ($0.name, $0) })
            let allOpts = Set(preMap.keys).union(postMap.keys).sorted()
            for o in allOpts {
                let pv = preMap[o]?.value ?? .null
                let qv = postMap[o]?.value ?? .null
                if pv != qv {
                    diffs.append(ConfigSettingDiff(groupName: g, optionName: o, baselineValue: pv, candidateValue: qv))
                }
            }
        }
        return diffs
    }

    private func decodeDiffs(_ json: String) throws -> [ConfigSettingDiff] {
        guard let data = json.data(using: .utf8) else {
            throw OverdriveError.malformedBenchmark("Invalid UTF-8 in stored diffs JSON")
        }
        return try JSONDecoder().decode([ConfigSettingDiff].self, from: data)
    }

    private func sha256Hex(_ data: Data) -> String {
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        data.withUnsafeBytes { buf in
            _ = CC_SHA256(buf.baseAddress, CC_LONG(data.count), &digest)
        }
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func canonicalizeParentAndName(_ path: String) -> String {
        let url = URL(fileURLWithPath: path)
        let parentResolved = url.deletingLastPathComponent().resolvingSymlinksInPath()
        return parentResolved.appendingPathComponent(url.lastPathComponent).path
    }
}
