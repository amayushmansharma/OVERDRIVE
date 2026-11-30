# Local Persistence Report

**Implementation:** `Sources/OverdrivePersistence/Models/PersistenceModels.swift`, `SQLite/SQLiteDatabase.swift`, `Migrations/OverdriveMigrations.swift`, `Repository/OverdriveRepository.swift`.

## 1. SQLite Engine & Storage Security
- **Engine:** System `libsqlite3` (v3.51.0 on macOS 26.7.2), zero external ORM dependencies.
- **Default Location:** `~/Library/Application Support/OVERDRIVE/overdrive.sqlite3` and `~/Library/Application Support/OVERDRIVE/Backups/`, separated cleanly from any workspace or bundle path (`PersistenceLocation`).
- **Symlink Refusal:** `SQLiteDatabase.init` runs `lstat` on existing paths and refuses non-regular files/symlinks (`OverdriveError.permissionDenied`).
- **Concurrency & Durability:** `WAL` journal mode, `synchronous = NORMAL`, `foreign_keys = ON`, `busy_timeout = 5000 ms`, strict `SQLITE_TRANSIENT` parameterized bindings, isolated inside `actor OverdriveRepository`.

## 2. Schema Tables & Migrations (`v1 -> v2`)
`OverdriveSchemaMigrations.currentVersion = 2` manages 11 tables + `schema_migrations`:
- `game_library_entries`
- `gaming_sessions` (extended non-destructively in `v2` with `thermal_max_state`)
- `session_telemetry_points` (composite key `(session_id, sample_index)`, `ON DELETE CASCADE`, pruned per session by `maxPointsPerSession`)
- `imported_benchmarks` (`idx_benchmarks_game` added in `v2`)
- `benchmark_comparisons` (extended in `v2` with `noise_floor_pct`)
- `user_preferences`, `user_profiles`, `recommendation_history`
- `configuration_backups`, `optimization_transactions`, `restoration_records`

**Safety Verification:** Tested in `OverdrivePersistenceTests` (`migrationsAndSafety` and `persistenceCRUDAndRetention`): verifies non-destructive migration preserving legacy `v1` rows, fails closed without overwriting data when encountering future schema version `99`, refuses symlink DB paths, prunes `10` telemetry points cleanly down to configured max `5`, and persists data across repository reopen.
