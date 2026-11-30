import Foundation
import OverdriveCore

public actor OverdriveRepository {
    private let db: SQLiteDatabase
    private let backupsDirectoryURL: URL?

    public init(databasePath: String, backupsDirectoryURL: URL? = nil) throws {
        self.db = try SQLiteDatabase(path: databasePath)
        self.backupsDirectoryURL = backupsDirectoryURL
        try OverdriveSchemaMigrations.migrate(self.db)
    }

    public init(applicationSupport: Bool = true) throws {
        let dbURL = try PersistenceLocation.defaultDatabaseURL()
        let backupsURL = try PersistenceLocation.defaultBackupsDirectory()
        self.db = try SQLiteDatabase(path: dbURL.path)
        self.backupsDirectoryURL = backupsURL
        try OverdriveSchemaMigrations.migrate(self.db)
    }

    public var databasePath: String { db.databasePath }
    public var backupsDirectory: URL? { backupsDirectoryURL }

    public func schemaVersion() throws -> Int {
        try OverdriveSchemaMigrations.currentAppliedVersion(on: db)
    }

    // MARK: - Game Library

    public func upsertGame(_ game: PersistedGameEntry) throws {
        try db.execute("""
            INSERT INTO game_library_entries (
                game_id, display_name, bundle_identifier, application_path, executable_path,
                runtime_classification, launcher_classification, is_custom_registered, adapter_id, notes,
                created_at_utc, updated_at_utc
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(game_id) DO UPDATE SET
                display_name = excluded.display_name,
                bundle_identifier = excluded.bundle_identifier,
                application_path = excluded.application_path,
                executable_path = excluded.executable_path,
                runtime_classification = excluded.runtime_classification,
                launcher_classification = excluded.launcher_classification,
                is_custom_registered = excluded.is_custom_registered,
                adapter_id = excluded.adapter_id,
                notes = excluded.notes,
                updated_at_utc = excluded.updated_at_utc;
        """, bindings: [
            .text(game.gameId),
            .text(game.displayName),
            optText(game.bundleIdentifier),
            optText(game.applicationPath),
            optText(game.executablePath),
            .text(game.runtimeClassification),
            .text(game.launcherClassification),
            .integer(game.isCustomRegistered ? 1 : 0),
            optText(game.adapterId),
            optText(game.notes),
            .text(game.createdAtUTC),
            .text(game.updatedAtUTC)
        ])
    }

    public func deleteGame(gameId: String) throws {
        try db.execute("DELETE FROM game_library_entries WHERE game_id = ?;", bindings: [.text(gameId)])
    }

    public func listGames(customOnly: Bool = false) throws -> [PersistedGameEntry] {
        let sql = customOnly
            ? "SELECT * FROM game_library_entries WHERE is_custom_registered = 1 ORDER BY display_name COLLATE NOCASE ASC;"
            : "SELECT * FROM game_library_entries ORDER BY display_name COLLATE NOCASE ASC;"
        let rows = try db.query(sql)
        return rows.compactMap { row in
            guard let gid = str(row["game_id"]),
                  let name = str(row["display_name"]),
                  let rt = str(row["runtime_classification"]),
                  let lt = str(row["launcher_classification"]),
                  let created = str(row["created_at_utc"]),
                  let updated = str(row["updated_at_utc"]) else { return nil }
            return PersistedGameEntry(
                gameId: gid,
                displayName: name,
                bundleIdentifier: str(row["bundle_identifier"]),
                applicationPath: str(row["application_path"]),
                executablePath: str(row["executable_path"]),
                runtimeClassification: rt,
                launcherClassification: lt,
                isCustomRegistered: (i64(row["is_custom_registered"]) ?? 0) != 0,
                adapterId: str(row["adapter_id"]),
                notes: str(row["notes"]),
                createdAtUTC: created,
                updatedAtUTC: updated
            )
        }
    }

    // MARK: - Sessions & Telemetry

    public func saveSession(_ session: PersistedGamingSession) throws {
        let memJSON = try encodeStringArray(session.memoryPressureStates)
        let thermJSON = try encodeStringArray(session.thermalStatesObserved)
        let warnJSON = try encodeStringArray(session.warnings)

        try db.execute("""
            INSERT INTO gaming_sessions (
                session_id, game_id, game_name, runtime_classification, launcher_classification, adapter_id,
                start_time_utc, end_time_utc, duration_s, host_model, os_version, os_build,
                sample_count, missed_deadlines, cpu_system_median_pct, target_cpu_median_pct,
                target_phys_footprint_max_bytes, memory_pressure_json, thermal_states_json,
                power_experimental_enabled, cpu_mean_power_w, gpu_mean_power_w,
                monitoring_status, warnings_json, config_fingerprint,
                verified_bench_rendered_fps, verified_bench_presentation_fps,
                completion_state, thermal_max_state
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(session_id) DO UPDATE SET
                end_time_utc = excluded.end_time_utc,
                duration_s = excluded.duration_s,
                sample_count = excluded.sample_count,
                missed_deadlines = excluded.missed_deadlines,
                cpu_system_median_pct = excluded.cpu_system_median_pct,
                target_cpu_median_pct = excluded.target_cpu_median_pct,
                target_phys_footprint_max_bytes = excluded.target_phys_footprint_max_bytes,
                memory_pressure_json = excluded.memory_pressure_json,
                thermal_states_json = excluded.thermal_states_json,
                power_experimental_enabled = excluded.power_experimental_enabled,
                cpu_mean_power_w = excluded.cpu_mean_power_w,
                gpu_mean_power_w = excluded.gpu_mean_power_w,
                monitoring_status = excluded.monitoring_status,
                warnings_json = excluded.warnings_json,
                config_fingerprint = excluded.config_fingerprint,
                verified_bench_rendered_fps = excluded.verified_bench_rendered_fps,
                verified_bench_presentation_fps = excluded.verified_bench_presentation_fps,
                completion_state = excluded.completion_state,
                thermal_max_state = excluded.thermal_max_state;
        """, bindings: [
            .text(session.sessionId),
            .text(session.gameId),
            .text(session.gameName),
            .text(session.runtimeClassification),
            .text(session.launcherClassification),
            optText(session.adapterId),
            .text(session.startTimeUTC),
            optText(session.endTimeUTC),
            .double(session.durationSeconds),
            .text(session.hostModel),
            .text(session.osVersion),
            .text(session.osBuild),
            .integer(Int64(session.sampleCount)),
            .integer(Int64(session.missedDeadlines)),
            optDouble(session.cpuSystemMedianPct),
            optDouble(session.targetProcessCPUMedianPct),
            optUInt64(session.targetProcessPhysFootprintMaxBytes),
            .text(memJSON),
            .text(thermJSON),
            .integer(session.powerExperimentalEnabled ? 1 : 0),
            optDouble(session.cpuMeanPowerW),
            optDouble(session.gpuMeanPowerW),
            .text(session.monitoringStatus),
            .text(warnJSON),
            optText(session.configurationFingerprint),
            optDouble(session.verifiedBenchmarkRenderedFPS),
            optDouble(session.verifiedBenchmarkPresentationFPS),
            .text(session.completionState.rawValue),
            optText(session.thermalMaxState)
        ])
    }

    public func listSessions(limit: Int = 100) throws -> [PersistedGamingSession] {
        let rows = try db.query(
            "SELECT * FROM gaming_sessions ORDER BY start_time_utc DESC LIMIT ?;",
            bindings: [.integer(Int64(max(1, limit)))]
        )
        return rows.compactMap { row -> PersistedGamingSession? in
            guard let sid = str(row["session_id"]),
                  let gid = str(row["game_id"]),
                  let gname = str(row["game_name"]),
                  let rt = str(row["runtime_classification"]),
                  let lt = str(row["launcher_classification"]),
                  let start = str(row["start_time_utc"]),
                  let host = str(row["host_model"]),
                  let osVer = str(row["os_version"]),
                  let osBuild = str(row["os_build"]),
                  let monStatus = str(row["monitoring_status"]),
                  let compRaw = str(row["completion_state"]),
                  let compState = SessionCompletionState(rawValue: compRaw) else { return nil }
            return PersistedGamingSession(
                sessionId: sid,
                gameId: gid,
                gameName: gname,
                runtimeClassification: rt,
                launcherClassification: lt,
                adapterId: str(row["adapter_id"]),
                startTimeUTC: start,
                endTimeUTC: str(row["end_time_utc"]),
                durationSeconds: dbl(row["duration_s"]) ?? 0,
                hostModel: host,
                osVersion: osVer,
                osBuild: osBuild,
                sampleCount: Int(i64(row["sample_count"]) ?? 0),
                missedDeadlines: Int(i64(row["missed_deadlines"]) ?? 0),
                cpuSystemMedianPct: dbl(row["cpu_system_median_pct"]),
                targetProcessCPUMedianPct: dbl(row["target_cpu_median_pct"]),
                targetProcessPhysFootprintMaxBytes: i64(row["target_phys_footprint_max_bytes"]).flatMap { $0 >= 0 ? UInt64($0) : nil },
                memoryPressureStates: decodeStringArray(str(row["memory_pressure_json"])),
                thermalStatesObserved: decodeStringArray(str(row["thermal_states_json"])),
                thermalMaxState: str(row["thermal_max_state"]),
                powerExperimentalEnabled: (i64(row["power_experimental_enabled"]) ?? 0) != 0,
                cpuMeanPowerW: dbl(row["cpu_mean_power_w"]),
                gpuMeanPowerW: dbl(row["gpu_mean_power_w"]),
                monitoringStatus: monStatus,
                warnings: decodeStringArray(str(row["warnings_json"])),
                configurationFingerprint: str(row["config_fingerprint"]),
                verifiedBenchmarkRenderedFPS: dbl(row["verified_bench_rendered_fps"]),
                verifiedBenchmarkPresentationFPS: dbl(row["verified_bench_presentation_fps"]),
                completionState: compState
            )
        }
    }

    public func appendTelemetryPoints(_ points: [PersistedTelemetryPoint], maxPointsPerSession: Int = 3600) throws {
        guard !points.isEmpty else { return }
        try db.inTransaction {
            for pt in points {
                try db.execute("""
                    INSERT OR REPLACE INTO session_telemetry_points (
                        session_id, sample_index, wall_time_utc, monotonic_timestamp_ns,
                        system_cpu_pct, target_cpu_pct, target_phys_footprint_bytes, swap_used_bytes,
                        memory_pressure, thermal_state, low_power_mode, ac_attached, cpu_power_w, gpu_power_w
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
                """, bindings: [
                    .text(pt.sessionId),
                    .integer(Int64(pt.sampleIndex)),
                    .text(pt.wallTimeUTC),
                    .integer(Int64(bitPattern: pt.monotonicTimestampNs)),
                    optDouble(pt.systemCPUPct),
                    optDouble(pt.targetCPUPct),
                    optUInt64(pt.targetPhysFootprintBytes),
                    optUInt64(pt.swapUsedBytes),
                    optText(pt.memoryPressure),
                    optText(pt.thermalState),
                    pt.lowPowerMode.map { .integer($0 ? 1 : 0) } ?? .null,
                    pt.acAttached.map { .integer($0 ? 1 : 0) } ?? .null,
                    optDouble(pt.cpuPowerW),
                    optDouble(pt.gpuPowerW)
                ])
            }
            if maxPointsPerSession > 0, let sid = points.first?.sessionId {
                try db.execute("""
                    DELETE FROM session_telemetry_points
                    WHERE session_id = ?
                      AND sample_index NOT IN (
                        SELECT sample_index FROM session_telemetry_points
                        WHERE session_id = ?
                        ORDER BY sample_index DESC
                        LIMIT ?
                      );
                """, bindings: [.text(sid), .text(sid), .integer(Int64(maxPointsPerSession))])
            }
        }
    }

    public func fetchTelemetryPoints(sessionId: String, limit: Int = 3600) throws -> [PersistedTelemetryPoint] {
        let rows = try db.query(
            "SELECT * FROM session_telemetry_points WHERE session_id = ? ORDER BY sample_index ASC LIMIT ?;",
            bindings: [.text(sessionId), .integer(Int64(max(1, limit)))]
        )
        return rows.compactMap { row in
            guard let sid = str(row["session_id"]),
                  let idx = i64(row["sample_index"]),
                  let wall = str(row["wall_time_utc"]),
                  let mono = i64(row["monotonic_timestamp_ns"]) else { return nil }
            return PersistedTelemetryPoint(
                sessionId: sid,
                sampleIndex: Int(idx),
                wallTimeUTC: wall,
                monotonicTimestampNs: UInt64(bitPattern: mono),
                systemCPUPct: dbl(row["system_cpu_pct"]),
                targetCPUPct: dbl(row["target_cpu_pct"]),
                targetPhysFootprintBytes: i64(row["target_phys_footprint_bytes"]).flatMap { $0 >= 0 ? UInt64($0) : nil },
                swapUsedBytes: i64(row["swap_used_bytes"]).flatMap { $0 >= 0 ? UInt64($0) : nil },
                memoryPressure: str(row["memory_pressure"]),
                thermalState: str(row["thermal_state"]),
                lowPowerMode: i64(row["low_power_mode"]).map { $0 != 0 },
                acAttached: i64(row["ac_attached"]).map { $0 != 0 },
                cpuPowerW: dbl(row["cpu_power_w"]),
                gpuPowerW: dbl(row["gpu_power_w"])
            )
        }
    }

    // MARK: - Benchmarks & Comparisons

    public func saveBenchmark(_ bench: PersistedImportedBenchmark) throws {
        try db.execute("""
            INSERT OR REPLACE INTO imported_benchmarks (
                benchmark_id, game_id, session_id, source_path, imported_at_utc,
                completeness_status, frame_generation_status, rendered_avg_fps, presentation_avg_fps,
                one_pct_low_fps, p99_frame_time_ms, total_duration_s, config_fingerprint, report_json
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """, bindings: [
            .text(bench.benchmarkId),
            .text(bench.gameId),
            optText(bench.sessionId),
            .text(bench.sourcePath),
            .text(bench.importedAtUTC),
            .text(bench.completenessStatus),
            .text(bench.frameGenerationStatus),
            .double(bench.renderedAvgFPS),
            optDouble(bench.presentationAvgFPS),
            .double(bench.onePctLowFPS),
            .double(bench.p99FrameTimeMs),
            .double(bench.totalDurationSeconds),
            optText(bench.configFingerprint),
            .text(bench.reportJSON)
        ])
    }

    public func listBenchmarks(gameId: String? = nil, limit: Int = 100) throws -> [PersistedImportedBenchmark] {
        let rows: [[String: SQLiteValue]]
        if let gid = gameId {
            rows = try db.query(
                "SELECT * FROM imported_benchmarks WHERE game_id = ? ORDER BY imported_at_utc DESC LIMIT ?;",
                bindings: [.text(gid), .integer(Int64(max(1, limit)))]
            )
        } else {
            rows = try db.query(
                "SELECT * FROM imported_benchmarks ORDER BY imported_at_utc DESC LIMIT ?;",
                bindings: [.integer(Int64(max(1, limit)))]
            )
        }
        return rows.compactMap { row in
            guard let bid = str(row["benchmark_id"]),
                  let gid = str(row["game_id"]),
                  let src = str(row["source_path"]),
                  let imp = str(row["imported_at_utc"]),
                  let comp = str(row["completeness_status"]),
                  let fg = str(row["frame_generation_status"]),
                  let rfps = dbl(row["rendered_avg_fps"]),
                  let low1 = dbl(row["one_pct_low_fps"]),
                  let p99 = dbl(row["p99_frame_time_ms"]),
                  let dur = dbl(row["total_duration_s"]),
                  let rep = str(row["report_json"]) else { return nil }
            return PersistedImportedBenchmark(
                benchmarkId: bid,
                gameId: gid,
                sessionId: str(row["session_id"]),
                sourcePath: src,
                importedAtUTC: imp,
                completenessStatus: comp,
                frameGenerationStatus: fg,
                renderedAvgFPS: rfps,
                presentationAvgFPS: dbl(row["presentation_avg_fps"]),
                onePctLowFPS: low1,
                p99FrameTimeMs: p99,
                totalDurationSeconds: dur,
                configFingerprint: str(row["config_fingerprint"]),
                reportJSON: rep
            )
        }
    }

    public func saveBenchmarkComparison(_ cmp: PersistedBenchmarkComparison) throws {
        try db.execute("""
            INSERT OR REPLACE INTO benchmark_comparisons (
                comparison_id, baseline_benchmark_id, candidate_benchmark_id, compared_at_utc,
                comparability_status, rendered_fps_delta_pct, one_pct_low_delta_pct, report_json, noise_floor_pct
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
        """, bindings: [
            .text(cmp.comparisonId),
            .text(cmp.baselineBenchmarkId),
            .text(cmp.candidateBenchmarkId),
            .text(cmp.comparedAtUTC),
            .text(cmp.comparabilityStatus),
            optDouble(cmp.renderedFPSDeltaPct),
            optDouble(cmp.onePctLowDeltaPct),
            .text(cmp.reportJSON),
            optDouble(cmp.noiseFloorPct)
        ])
    }

    public func listBenchmarkComparisons(limit: Int = 50) throws -> [PersistedBenchmarkComparison] {
        let rows = try db.query(
            "SELECT * FROM benchmark_comparisons ORDER BY compared_at_utc DESC LIMIT ?;",
            bindings: [.integer(Int64(max(1, limit)))]
        )
        return rows.compactMap { row in
            guard let cid = str(row["comparison_id"]),
                  let bid = str(row["baseline_benchmark_id"]),
                  let cand = str(row["candidate_benchmark_id"]),
                  let ts = str(row["compared_at_utc"]),
                  let status = str(row["comparability_status"]),
                  let json = str(row["report_json"]) else { return nil }
            return PersistedBenchmarkComparison(
                comparisonId: cid,
                baselineBenchmarkId: bid,
                candidateBenchmarkId: cand,
                comparedAtUTC: ts,
                comparabilityStatus: status,
                renderedFPSDeltaPct: dbl(row["rendered_fps_delta_pct"]),
                onePctLowDeltaPct: dbl(row["one_pct_low_delta_pct"]),
                noiseFloorPct: dbl(row["noise_floor_pct"]),
                reportJSON: json
            )
        }
    }

    // MARK: - Preferences, Profiles & Recommendation History

    public func savePreferences(_ prefs: PersistedUserPreferences) throws {
        let json = try SafeJSON.encodeLine(prefs)
        try db.execute("""
            INSERT INTO user_preferences (singleton_key, prefs_json, updated_at_utc)
            VALUES (1, ?, ?)
            ON CONFLICT(singleton_key) DO UPDATE SET
                prefs_json = excluded.prefs_json,
                updated_at_utc = excluded.updated_at_utc;
        """, bindings: [.text(json), .text(OverdriveClock.wallClockISO8601())])
    }

    public func loadPreferences() throws -> PersistedUserPreferences {
        let rows = try db.query("SELECT prefs_json FROM user_preferences WHERE singleton_key = 1;")
        guard let raw = rows.first.flatMap({ str($0["prefs_json"]) }),
              let data = raw.data(using: .utf8) else {
            return PersistedUserPreferences()
        }
        return try JSONDecoder().decode(PersistedUserPreferences.self, from: data)
    }

    public func saveProfile(_ profile: PersistedProfileDefinition) throws {
        try db.execute("""
            INSERT OR REPLACE INTO user_profiles (
                profile_id, name, preset_kind, target_fps_cap, settings_json, is_custom, updated_at_utc
            ) VALUES (?, ?, ?, ?, ?, ?, ?);
        """, bindings: [
            .text(profile.profileId),
            .text(profile.name),
            .text(profile.presetKind),
            profile.targetFPSCap.map { .integer(Int64($0)) } ?? .null,
            .text(profile.settingsJSON),
            .integer(profile.isCustom ? 1 : 0),
            .text(profile.updatedAtUTC)
        ])
    }

    public func listProfiles() throws -> [PersistedProfileDefinition] {
        let rows = try db.query("SELECT * FROM user_profiles ORDER BY is_custom ASC, name ASC;")
        return rows.compactMap { row in
            guard let pid = str(row["profile_id"]),
                  let name = str(row["name"]),
                  let kind = str(row["preset_kind"]),
                  let sjson = str(row["settings_json"]),
                  let ts = str(row["updated_at_utc"]) else { return nil }
            return PersistedProfileDefinition(
                profileId: pid,
                name: name,
                presetKind: kind,
                targetFPSCap: i64(row["target_fps_cap"]).map { Int($0) },
                settingsJSON: sjson,
                isCustom: (i64(row["is_custom"]) ?? 0) != 0,
                updatedAtUTC: ts
            )
        }
    }

    public func recordRecommendation(_ record: PersistedRecommendationRecord) throws {
        try db.execute("""
            INSERT OR REPLACE INTO recommendation_history (
                record_id, recommendation_id, game_id, created_at_utc, confidence, user_decision, summary_text, payload_json
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?);
        """, bindings: [
            .text(record.recordId),
            .text(record.recommendationId),
            .text(record.gameId),
            .text(record.createdAtUTC),
            .text(record.confidence),
            .text(record.userDecision),
            .text(record.summaryText),
            .text(record.payloadJSON)
        ])
    }

    public func listRecommendationHistory(limit: Int = 100) throws -> [PersistedRecommendationRecord] {
        let rows = try db.query(
            "SELECT * FROM recommendation_history ORDER BY created_at_utc DESC LIMIT ?;",
            bindings: [.integer(Int64(max(1, limit)))]
        )
        return rows.compactMap { row in
            guard let rid = str(row["record_id"]),
                  let recId = str(row["recommendation_id"]),
                  let gid = str(row["game_id"]),
                  let ts = str(row["created_at_utc"]),
                  let conf = str(row["confidence"]),
                  let dec = str(row["user_decision"]),
                  let txt = str(row["summary_text"]),
                  let payload = str(row["payload_json"]) else { return nil }
            return PersistedRecommendationRecord(
                recordId: rid,
                recommendationId: recId,
                gameId: gid,
                createdAtUTC: ts,
                confidence: conf,
                userDecision: dec,
                summaryText: txt,
                payloadJSON: payload
            )
        }
    }

    // MARK: - Backups, Transactions & Restoration Journal

    public func saveBackup(_ backup: PersistedConfigurationBackup) throws {
        try db.execute("""
            INSERT OR REPLACE INTO configuration_backups (
                backup_id, transaction_id, game_id, config_path, original_sha256,
                original_inode, original_permissions_mode, backup_file_path, backup_sha256, created_at_utc
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """, bindings: [
            .text(backup.backupId),
            .text(backup.transactionId),
            .text(backup.gameId),
            .text(backup.configPath),
            .text(backup.originalSHA256),
            .integer(Int64(bitPattern: backup.originalInode)),
            .integer(Int64(backup.originalPermissionsMode)),
            .text(backup.backupFilePath),
            .text(backup.backupSHA256),
            .text(backup.createdAtUTC)
        ])
    }

    public func loadBackup(backupId: String) throws -> PersistedConfigurationBackup? {
        let rows = try db.query("SELECT * FROM configuration_backups WHERE backup_id = ?;", bindings: [.text(backupId)])
        guard let row = rows.first,
              let bid = str(row["backup_id"]),
              let tid = str(row["transaction_id"]),
              let gid = str(row["game_id"]),
              let path = str(row["config_path"]),
              let osha = str(row["original_sha256"]),
              let oino = i64(row["original_inode"]),
              let omode = i64(row["original_permissions_mode"]),
              let bpath = str(row["backup_file_path"]),
              let bsha = str(row["backup_sha256"]),
              let ts = str(row["created_at_utc"]) else { return nil }
        return PersistedConfigurationBackup(
            backupId: bid,
            transactionId: tid,
            gameId: gid,
            configPath: path,
            originalSHA256: osha,
            originalInode: UInt64(bitPattern: oino),
            originalPermissionsMode: Int32(omode),
            backupFilePath: bpath,
            backupSHA256: bsha,
            createdAtUTC: ts
        )
    }

    public func saveTransaction(_ tx: PersistedOptimizationTransaction) throws {
        try db.execute("""
            INSERT OR REPLACE INTO optimization_transactions (
                transaction_id, game_id, adapter_id, config_path, original_file_inode, original_sha256,
                original_settings_json, proposed_settings_json, exact_diff_json, resulting_sha256, resulting_inode,
                approval_state, backup_id, transaction_state, verification_detail, restoration_status,
                created_at_utc, updated_at_utc
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """, bindings: [
            .text(tx.transactionId),
            .text(tx.gameId),
            .text(tx.adapterId),
            .text(tx.configPath),
            .integer(Int64(bitPattern: tx.originalFileInode)),
            .text(tx.originalSHA256),
            .text(tx.originalSettingsJSON),
            .text(tx.proposedSettingsJSON),
            .text(tx.exactDiffJSON),
            optText(tx.resultingSHA256),
            optUInt64(tx.resultingInode),
            .text(tx.approvalState.rawValue),
            optText(tx.backupId),
            .text(tx.transactionState.rawValue),
            optText(tx.verificationDetail),
            optText(tx.restorationStatus),
            .text(tx.createdAtUTC),
            .text(tx.updatedAtUTC)
        ])
    }

    public func loadTransaction(transactionId: String) throws -> PersistedOptimizationTransaction? {
        let rows = try db.query("SELECT * FROM optimization_transactions WHERE transaction_id = ?;", bindings: [.text(transactionId)])
        return rows.first.flatMap(decodeTransaction)
    }

    public func listTransactions(limit: Int = 100) throws -> [PersistedOptimizationTransaction] {
        let rows = try db.query(
            "SELECT * FROM optimization_transactions ORDER BY created_at_utc DESC LIMIT ?;",
            bindings: [.integer(Int64(max(1, limit)))]
        )
        return rows.compactMap(decodeTransaction)
    }

    public func loadInterruptedTransactions() throws -> [PersistedOptimizationTransaction] {
        let rows = try db.query(
            "SELECT * FROM optimization_transactions WHERE transaction_state IN ('applying', 'restoring', 'recovery_required') ORDER BY updated_at_utc DESC;"
        )
        return rows.compactMap(decodeTransaction)
    }

    public func saveRestorationRecord(_ rec: PersistedRestorationRecord) throws {
        try db.execute("""
            INSERT OR REPLACE INTO restoration_records (
                restoration_id, transaction_id, backup_id, status, detail, verified_sha256, created_at_utc
            ) VALUES (?, ?, ?, ?, ?, ?, ?);
        """, bindings: [
            .text(rec.restorationId),
            .text(rec.transactionId),
            .text(rec.backupId),
            .text(rec.status),
            .text(rec.detail),
            optText(rec.verifiedSHA256),
            .text(rec.createdAtUTC)
        ])
    }

    public func listRestorationRecords(transactionId: String? = nil) throws -> [PersistedRestorationRecord] {
        let rows: [[String: SQLiteValue]]
        if let tid = transactionId {
            rows = try db.query("SELECT * FROM restoration_records WHERE transaction_id = ? ORDER BY created_at_utc DESC;", bindings: [.text(tid)])
        } else {
            rows = try db.query("SELECT * FROM restoration_records ORDER BY created_at_utc DESC;")
        }
        return rows.compactMap { row in
            guard let rid = str(row["restoration_id"]),
                  let tid = str(row["transaction_id"]),
                  let bid = str(row["backup_id"]),
                  let st = str(row["status"]),
                  let dt = str(row["detail"]),
                  let ts = str(row["created_at_utc"]) else { return nil }
            return PersistedRestorationRecord(
                restorationId: rid,
                transactionId: tid,
                backupId: bid,
                status: st,
                detail: dt,
                verifiedSHA256: str(row["verified_sha256"]),
                createdAtUTC: ts
            )
        }
    }

    // MARK: - Helpers

    private func decodeTransaction(_ row: [String: SQLiteValue]) -> PersistedOptimizationTransaction? {
        guard let tid = str(row["transaction_id"]),
              let gid = str(row["game_id"]),
              let aid = str(row["adapter_id"]),
              let path = str(row["config_path"]),
              let oino = i64(row["original_file_inode"]),
              let osha = str(row["original_sha256"]),
              let origS = str(row["original_settings_json"]),
              let propS = str(row["proposed_settings_json"]),
              let diffS = str(row["exact_diff_json"]),
              let appRaw = str(row["approval_state"]),
              let approval = TransactionApprovalState(rawValue: appRaw),
              let stateRaw = str(row["transaction_state"]),
              let txState = ConfigurationTransactionState(rawValue: stateRaw),
              let created = str(row["created_at_utc"]),
              let updated = str(row["updated_at_utc"]) else { return nil }
        return PersistedOptimizationTransaction(
            transactionId: tid,
            gameId: gid,
            adapterId: aid,
            configPath: path,
            originalFileInode: UInt64(bitPattern: oino),
            originalSHA256: osha,
            originalSettingsJSON: origS,
            proposedSettingsJSON: propS,
            exactDiffJSON: diffS,
            resultingSHA256: str(row["resulting_sha256"]),
            resultingInode: i64(row["resulting_inode"]).map { UInt64(bitPattern: $0) },
            approvalState: approval,
            backupId: str(row["backup_id"]),
            transactionState: txState,
            verificationDetail: str(row["verification_detail"]),
            restorationStatus: str(row["restoration_status"]),
            createdAtUTC: created,
            updatedAtUTC: updated
        )
    }

    private func optText(_ v: String?) -> SQLiteValue { v.map { .text($0) } ?? .null }
    private func optDouble(_ v: Double?) -> SQLiteValue { v.map { .double($0) } ?? .null }
    private func optUInt64(_ v: UInt64?) -> SQLiteValue { v.map { .integer(Int64(bitPattern: $0)) } ?? .null }
    private func str(_ v: SQLiteValue?) -> String? {
        guard case .text(let s) = v else { return nil }
        return s
    }
    private func i64(_ v: SQLiteValue?) -> Int64? {
        guard case .integer(let i) = v else { return nil }
        return i
    }
    private func dbl(_ v: SQLiteValue?) -> Double? {
        switch v {
        case .double(let d): return d
        case .integer(let i): return Double(i)
        default: return nil
        }
    }
    private func encodeStringArray(_ vals: [String]) throws -> String {
        try SafeJSON.encodeLine(vals)
    }
    private func decodeStringArray(_ json: String?) -> [String] {
        guard let data = json?.data(using: .utf8),
              let arr = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return arr
    }
}
