import Foundation
import Testing
@testable import OverdriveCore
@testable import OverdrivePersistence

@Suite("OverdrivePersistence Tests")
struct OverdrivePersistenceTests {
    @Test("SQLite schema migrates v1->v2 safely without losing user data and blocks downgrades")
    func migrationsAndSafety() async throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("od_pers_mig_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let dbPath = tmpDir.appendingPathComponent("test.sqlite3").path

        // Seed v1 schema manually and insert a row, then run OverdriveRepository migration
        do {
            let db = try SQLiteDatabase(path: dbPath)
            try db.execute("""
                CREATE TABLE schema_migrations (version INTEGER PRIMARY KEY, description TEXT NOT NULL, applied_at_utc TEXT NOT NULL);
                INSERT INTO schema_migrations VALUES (1, 'v1', '2026-11-30T00:00:00Z');
                CREATE TABLE gaming_sessions (
                    session_id TEXT PRIMARY KEY, game_id TEXT NOT NULL, game_name TEXT NOT NULL,
                    runtime_classification TEXT NOT NULL, launcher_classification TEXT NOT NULL, adapter_id TEXT,
                    start_time_utc TEXT NOT NULL, end_time_utc TEXT, duration_s REAL NOT NULL DEFAULT 0,
                    host_model TEXT NOT NULL, os_version TEXT NOT NULL, os_build TEXT NOT NULL,
                    sample_count INTEGER NOT NULL DEFAULT 0, missed_deadlines INTEGER NOT NULL DEFAULT 0,
                    cpu_system_median_pct REAL, target_cpu_median_pct REAL, target_phys_footprint_max_bytes INTEGER,
                    memory_pressure_json TEXT NOT NULL, thermal_states_json TEXT NOT NULL,
                    power_experimental_enabled INTEGER NOT NULL DEFAULT 0, cpu_mean_power_w REAL, gpu_mean_power_w REAL,
                    monitoring_status TEXT NOT NULL, warnings_json TEXT NOT NULL, config_fingerprint TEXT,
                    verified_bench_rendered_fps REAL, verified_bench_presentation_fps REAL, completion_state TEXT NOT NULL
                );
                CREATE TABLE benchmark_comparisons (
                    comparison_id TEXT PRIMARY KEY, baseline_benchmark_id TEXT NOT NULL, candidate_benchmark_id TEXT NOT NULL,
                    compared_at_utc TEXT NOT NULL, comparability_status TEXT NOT NULL,
                    rendered_fps_delta_pct REAL, one_pct_low_delta_pct REAL, report_json TEXT NOT NULL
                );
                CREATE TABLE game_library_entries (game_id TEXT PRIMARY KEY, display_name TEXT NOT NULL, bundle_identifier TEXT, application_path TEXT, executable_path TEXT, runtime_classification TEXT NOT NULL, launcher_classification TEXT NOT NULL, is_custom_registered INTEGER NOT NULL DEFAULT 0, adapter_id TEXT, notes TEXT, created_at_utc TEXT NOT NULL, updated_at_utc TEXT NOT NULL);
                CREATE TABLE session_telemetry_points (session_id TEXT NOT NULL, sample_index INTEGER NOT NULL, wall_time_utc TEXT NOT NULL, monotonic_timestamp_ns INTEGER NOT NULL, system_cpu_pct REAL, target_cpu_pct REAL, target_phys_footprint_bytes INTEGER, swap_used_bytes INTEGER, memory_pressure TEXT, thermal_state TEXT, low_power_mode INTEGER, ac_attached INTEGER, cpu_power_w REAL, gpu_power_w REAL, PRIMARY KEY (session_id, sample_index));
                CREATE TABLE imported_benchmarks (benchmark_id TEXT PRIMARY KEY, game_id TEXT NOT NULL, session_id TEXT, source_path TEXT NOT NULL, imported_at_utc TEXT NOT NULL, completeness_status TEXT NOT NULL, frame_generation_status TEXT NOT NULL, rendered_avg_fps REAL NOT NULL, presentation_avg_fps REAL, one_pct_low_fps REAL NOT NULL, p99_frame_time_ms REAL NOT NULL, total_duration_s REAL NOT NULL, config_fingerprint TEXT, report_json TEXT NOT NULL);
                CREATE TABLE user_preferences (singleton_key INTEGER PRIMARY KEY, prefs_json TEXT NOT NULL, updated_at_utc TEXT NOT NULL);
                CREATE TABLE user_profiles (profile_id TEXT PRIMARY KEY, name TEXT NOT NULL, preset_kind TEXT NOT NULL, target_fps_cap INTEGER, settings_json TEXT NOT NULL, is_custom INTEGER NOT NULL DEFAULT 0, updated_at_utc TEXT NOT NULL);
                CREATE TABLE recommendation_history (record_id TEXT PRIMARY KEY, recommendation_id TEXT NOT NULL, game_id TEXT NOT NULL, created_at_utc TEXT NOT NULL, confidence TEXT NOT NULL, user_decision TEXT NOT NULL, summary_text TEXT NOT NULL, payload_json TEXT NOT NULL);
                CREATE TABLE configuration_backups (backup_id TEXT PRIMARY KEY, transaction_id TEXT NOT NULL, game_id TEXT NOT NULL, config_path TEXT NOT NULL, original_sha256 TEXT NOT NULL, original_inode INTEGER NOT NULL, original_permissions_mode INTEGER NOT NULL, backup_file_path TEXT NOT NULL, backup_sha256 TEXT NOT NULL, created_at_utc TEXT NOT NULL);
                CREATE TABLE optimization_transactions (transaction_id TEXT PRIMARY KEY, game_id TEXT NOT NULL, adapter_id TEXT NOT NULL, config_path TEXT NOT NULL, original_file_inode INTEGER NOT NULL, original_sha256 TEXT NOT NULL, original_settings_json TEXT NOT NULL, proposed_settings_json TEXT NOT NULL, exact_diff_json TEXT NOT NULL, resulting_sha256 TEXT, resulting_inode INTEGER, approval_state TEXT NOT NULL, backup_id TEXT, transaction_state TEXT NOT NULL, verification_detail TEXT, restoration_status TEXT, created_at_utc TEXT NOT NULL, updated_at_utc TEXT NOT NULL);
                CREATE TABLE restoration_records (restoration_id TEXT PRIMARY KEY, transaction_id TEXT NOT NULL, backup_id TEXT NOT NULL, status TEXT NOT NULL, detail TEXT NOT NULL, verified_sha256 TEXT, created_at_utc TEXT NOT NULL);
            """)
            try db.execute(
                "INSERT INTO gaming_sessions (session_id, game_id, game_name, runtime_classification, launcher_classification, start_time_utc, host_model, os_version, os_build, memory_pressure_json, thermal_states_json, monitoring_status, warnings_json, completion_state) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, '[]', '[]', 'stopped', '[]', 'complete');",
                bindings: [.text("sess_legacy"), .text("custom.1"), .text("TestGame"), .text("steam"), .text("steam"), .text("2026-11-30T00:00:00Z"), .text("Mac17,2"), .text("26.7.2"), .text("25G332")]
            )
            db.close()
        }

        let repo = try OverdriveRepository(databasePath: dbPath)
        let ver = try await repo.schemaVersion()
        #expect(ver == OverdriveSchemaMigrations.currentVersion)

        let sessions = try await repo.listSessions()
        #expect(sessions.count == 1)
        #expect(sessions[0].sessionId == "sess_legacy")
        #expect(sessions[0].verifiedBenchmarkRenderedFPS == nil)

        // Newer unknown schema version must fail closed without destroying data
        do {
            let db = try SQLiteDatabase(path: dbPath)
            try db.execute("INSERT INTO schema_migrations VALUES (99, 'future', '2030-01-01T00:00:00Z');")
            db.close()
        }
        var failedNewer = false
        do {
            _ = try OverdriveRepository(databasePath: dbPath)
        } catch {
            failedNewer = true
        }
        #expect(failedNewer)
    }

    @Test("Repository CRUD, bounded telemetry pruning, symlink refusal, and reload survive restarts")
    func persistenceCRUDAndRetention() async throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("od_pers_crud_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let dbPath = tmpDir.appendingPathComponent("overdrive.sqlite3").path

        // Reject symlink DB path
        let realTarget = tmpDir.appendingPathComponent("real.sqlite3").path
        FileManager.default.createFile(atPath: realTarget, contents: Data())
        let symPath = tmpDir.appendingPathComponent("evil_db.sqlite3").path
        try FileManager.default.createSymbolicLink(atPath: symPath, withDestinationPath: realTarget)
        var rejectedSymlink = false
        do {
            _ = try OverdriveRepository(databasePath: symPath)
        } catch {
            rejectedSymlink = true
        }
        #expect(rejectedSymlink)

        do {
            let repo = try OverdriveRepository(databasePath: dbPath)
            try await repo.savePreferences(PersistedUserPreferences(telemetryIntervalMs: 1000, experimentalPowerOptIn: false, autoDetectRunningGames: true, persistTelemetryHistory: true, maxTelemetryPointsPerSession: 5, selectedProfileId: "balanced"))
            try await repo.upsertGame(PersistedGameEntry(
                gameId: "custom.hollow", displayName: "Hollow Knight", bundleIdentifier: "com.teamcherry.hollow",
                runtimeClassification: "steam", launcherClassification: "steam", isCustomRegistered: true,
                createdAtUTC: "2026-11-30T10:00:00Z", updatedAtUTC: "2026-11-30T10:00:00Z"
            ))
            let sess = PersistedGamingSession(
                sessionId: "sess_1", gameId: "custom.hollow", gameName: "Hollow Knight",
                runtimeClassification: "steam", launcherClassification: "steam",
                startTimeUTC: "2026-11-30T10:01:00Z", endTimeUTC: "2026-11-30T10:02:00Z", durationSeconds: 60.0,
                hostModel: "Mac17,2", osVersion: "26.7.2", osBuild: "25G332", sampleCount: 10,
                memoryPressureStates: ["normal"], thermalStatesObserved: ["nominal"], thermalMaxState: "nominal",
                monitoringStatus: "stopped", completionState: .complete
            )
            try await repo.saveSession(sess)

            let pts = (0..<10).map { idx in
                PersistedTelemetryPoint(sessionId: "sess_1", sampleIndex: idx, wallTimeUTC: "2026-11-30T10:01:0\(idx)Z", monotonicTimestampNs: UInt64(1000 + idx), thermalState: "nominal")
            }
            try await repo.appendTelemetryPoints(pts, maxPointsPerSession: 5)
        }

        // Reopen fresh instance simulating app relaunch
        let repo2 = try OverdriveRepository(databasePath: dbPath)
        let prefs = try await repo2.loadPreferences()
        #expect(prefs.maxTelemetryPointsPerSession == 5)
        let games = try await repo2.listGames()
        #expect(games.count == 1 && games[0].displayName == "Hollow Knight")
        let storedPts = try await repo2.fetchTelemetryPoints(sessionId: "sess_1")
        #expect(storedPts.count == 5)
        #expect(storedPts.first?.sampleIndex == 5 && storedPts.last?.sampleIndex == 9)
    }
}
