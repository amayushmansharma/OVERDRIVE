import Foundation
import OverdriveCore

public enum OverdriveSchemaMigrations {
    public static let currentVersion: Int = 2

    public static func currentAppliedVersion(on db: SQLiteDatabase) throws -> Int {
        let tables = try db.query("SELECT name FROM sqlite_master WHERE type='table' AND name='schema_migrations';")
        if tables.isEmpty {
            return 0
        }
        let rows = try db.query("SELECT COALESCE(MAX(version), 0) AS max_v FROM schema_migrations;")
        if let row = rows.first, case .integer(let v) = row["max_v"] {
            return Int(v)
        }
        return 0
    }

    /// Additive, non-destructive forward migrations. Rejects future unsupported versions rather than wiping user data.
    public static func migrate(_ db: SQLiteDatabase) throws {
        try db.execute("""
            CREATE TABLE IF NOT EXISTS schema_migrations (
                version INTEGER PRIMARY KEY,
                description TEXT NOT NULL,
                applied_at_utc TEXT NOT NULL
            );
        """)

        let existing = try currentAppliedVersion(on: db)
        if existing > currentVersion {
            throw OverdriveError.malformedBenchmark(
                "Database schema version \(existing) is newer than supported version \(currentVersion); refusing destructive downgrade."
            )
        }

        if existing < 1 {
            try db.inTransaction {
                try applyV1(db)
                try db.execute(
                    "INSERT INTO schema_migrations (version, description, applied_at_utc) VALUES (?, ?, ?);",
                    bindings: [.integer(1), .text("Initial OVERDRIVE persistence schema"), .text(OverdriveClock.wallClockISO8601())]
                )
            }
        }

        if existing < 2 {
            try db.inTransaction {
                try applyV2(db)
                try db.execute(
                    "INSERT INTO schema_migrations (version, description, applied_at_utc) VALUES (?, ?, ?);",
                    bindings: [.integer(2), .text("Add thermal_max_state and noise_floor_pct columns"), .text(OverdriveClock.wallClockISO8601())]
                )
            }
        }
    }

    private static func applyV1(_ db: SQLiteDatabase) throws {
        try db.execute("""
            CREATE TABLE IF NOT EXISTS game_library_entries (
                game_id TEXT PRIMARY KEY,
                display_name TEXT NOT NULL,
                bundle_identifier TEXT,
                application_path TEXT,
                executable_path TEXT,
                runtime_classification TEXT NOT NULL,
                launcher_classification TEXT NOT NULL,
                is_custom_registered INTEGER NOT NULL DEFAULT 0,
                adapter_id TEXT,
                notes TEXT,
                created_at_utc TEXT NOT NULL,
                updated_at_utc TEXT NOT NULL
            );
        """)

        try db.execute("""
            CREATE TABLE IF NOT EXISTS gaming_sessions (
                session_id TEXT PRIMARY KEY,
                game_id TEXT NOT NULL,
                game_name TEXT NOT NULL,
                runtime_classification TEXT NOT NULL,
                launcher_classification TEXT NOT NULL,
                adapter_id TEXT,
                start_time_utc TEXT NOT NULL,
                end_time_utc TEXT,
                duration_s REAL NOT NULL DEFAULT 0,
                host_model TEXT NOT NULL,
                os_version TEXT NOT NULL,
                os_build TEXT NOT NULL,
                sample_count INTEGER NOT NULL DEFAULT 0,
                missed_deadlines INTEGER NOT NULL DEFAULT 0,
                cpu_system_median_pct REAL,
                target_cpu_median_pct REAL,
                target_phys_footprint_max_bytes INTEGER,
                memory_pressure_json TEXT NOT NULL,
                thermal_states_json TEXT NOT NULL,
                power_experimental_enabled INTEGER NOT NULL DEFAULT 0,
                cpu_mean_power_w REAL,
                gpu_mean_power_w REAL,
                monitoring_status TEXT NOT NULL,
                warnings_json TEXT NOT NULL,
                config_fingerprint TEXT,
                verified_bench_rendered_fps REAL,
                verified_bench_presentation_fps REAL,
                completion_state TEXT NOT NULL
            );
        """)

        try db.execute("""
            CREATE TABLE IF NOT EXISTS session_telemetry_points (
                session_id TEXT NOT NULL,
                sample_index INTEGER NOT NULL,
                wall_time_utc TEXT NOT NULL,
                monotonic_timestamp_ns INTEGER NOT NULL,
                system_cpu_pct REAL,
                target_cpu_pct REAL,
                target_phys_footprint_bytes INTEGER,
                swap_used_bytes INTEGER,
                memory_pressure TEXT,
                thermal_state TEXT,
                low_power_mode INTEGER,
                ac_attached INTEGER,
                cpu_power_w REAL,
                gpu_power_w REAL,
                PRIMARY KEY (session_id, sample_index),
                FOREIGN KEY (session_id) REFERENCES gaming_sessions(session_id) ON DELETE CASCADE
            );
        """)

        try db.execute("""
            CREATE TABLE IF NOT EXISTS imported_benchmarks (
                benchmark_id TEXT PRIMARY KEY,
                game_id TEXT NOT NULL,
                session_id TEXT,
                source_path TEXT NOT NULL,
                imported_at_utc TEXT NOT NULL,
                completeness_status TEXT NOT NULL,
                frame_generation_status TEXT NOT NULL,
                rendered_avg_fps REAL NOT NULL,
                presentation_avg_fps REAL,
                one_pct_low_fps REAL NOT NULL,
                p99_frame_time_ms REAL NOT NULL,
                total_duration_s REAL NOT NULL,
                config_fingerprint TEXT,
                report_json TEXT NOT NULL
            );
        """)

        try db.execute("""
            CREATE TABLE IF NOT EXISTS benchmark_comparisons (
                comparison_id TEXT PRIMARY KEY,
                baseline_benchmark_id TEXT NOT NULL,
                candidate_benchmark_id TEXT NOT NULL,
                compared_at_utc TEXT NOT NULL,
                comparability_status TEXT NOT NULL,
                rendered_fps_delta_pct REAL,
                one_pct_low_delta_pct REAL,
                report_json TEXT NOT NULL
            );
        """)

        try db.execute("""
            CREATE TABLE IF NOT EXISTS user_preferences (
                singleton_key INTEGER PRIMARY KEY CHECK (singleton_key = 1),
                prefs_json TEXT NOT NULL,
                updated_at_utc TEXT NOT NULL
            );
        """)

        try db.execute("""
            CREATE TABLE IF NOT EXISTS user_profiles (
                profile_id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                preset_kind TEXT NOT NULL,
                target_fps_cap INTEGER,
                settings_json TEXT NOT NULL,
                is_custom INTEGER NOT NULL DEFAULT 0,
                updated_at_utc TEXT NOT NULL
            );
        """)

        try db.execute("""
            CREATE TABLE IF NOT EXISTS recommendation_history (
                record_id TEXT PRIMARY KEY,
                recommendation_id TEXT NOT NULL,
                game_id TEXT NOT NULL,
                created_at_utc TEXT NOT NULL,
                confidence TEXT NOT NULL,
                user_decision TEXT NOT NULL,
                summary_text TEXT NOT NULL,
                payload_json TEXT NOT NULL
            );
        """)

        try db.execute("""
            CREATE TABLE IF NOT EXISTS configuration_backups (
                backup_id TEXT PRIMARY KEY,
                transaction_id TEXT NOT NULL,
                game_id TEXT NOT NULL,
                config_path TEXT NOT NULL,
                original_sha256 TEXT NOT NULL,
                original_inode INTEGER NOT NULL,
                original_permissions_mode INTEGER NOT NULL,
                backup_file_path TEXT NOT NULL,
                backup_sha256 TEXT NOT NULL,
                created_at_utc TEXT NOT NULL
            );
        """)

        try db.execute("""
            CREATE TABLE IF NOT EXISTS optimization_transactions (
                transaction_id TEXT PRIMARY KEY,
                game_id TEXT NOT NULL,
                adapter_id TEXT NOT NULL,
                config_path TEXT NOT NULL,
                original_file_inode INTEGER NOT NULL,
                original_sha256 TEXT NOT NULL,
                original_settings_json TEXT NOT NULL,
                proposed_settings_json TEXT NOT NULL,
                exact_diff_json TEXT NOT NULL,
                resulting_sha256 TEXT,
                resulting_inode INTEGER,
                approval_state TEXT NOT NULL,
                backup_id TEXT,
                transaction_state TEXT NOT NULL,
                verification_detail TEXT,
                restoration_status TEXT,
                created_at_utc TEXT NOT NULL,
                updated_at_utc TEXT NOT NULL
            );
        """)

        try db.execute("""
            CREATE TABLE IF NOT EXISTS restoration_records (
                restoration_id TEXT PRIMARY KEY,
                transaction_id TEXT NOT NULL,
                backup_id TEXT NOT NULL,
                status TEXT NOT NULL,
                detail TEXT NOT NULL,
                verified_sha256 TEXT,
                created_at_utc TEXT NOT NULL
            );
        """)

        try db.execute("CREATE INDEX IF NOT EXISTS idx_sessions_game_start ON gaming_sessions(game_id, start_time_utc DESC);")
        try db.execute("CREATE INDEX IF NOT EXISTS idx_tx_state ON optimization_transactions(transaction_state);")
    }

    private static func applyV2(_ db: SQLiteDatabase) throws {
        if !(try columnExists(db, table: "gaming_sessions", column: "thermal_max_state")) {
            try db.execute("ALTER TABLE gaming_sessions ADD COLUMN thermal_max_state TEXT;")
        }
        if !(try columnExists(db, table: "benchmark_comparisons", column: "noise_floor_pct")) {
            try db.execute("ALTER TABLE benchmark_comparisons ADD COLUMN noise_floor_pct REAL;")
        }
        try db.execute("CREATE INDEX IF NOT EXISTS idx_benchmarks_game ON imported_benchmarks(game_id, imported_at_utc DESC);")
    }

    private static func columnExists(_ db: SQLiteDatabase, table: String, column: String) throws -> Bool {
        let rows = try db.query("PRAGMA table_info(\(table));")
        return rows.contains { row in
            if case .text(let name) = row["name"] {
                return name == column
            }
            return false
        }
    }
}
