# Phase 4 Security Self-Review

## 1. Privilege, Process & Filesystem Boundaries
- **Zero `sudo` / Root Escalation:** All telemetry, readiness, game discovery, SQLite persistence, and configuration transactions operate strictly unprivileged under the current user account.
- **Zero Subprocess / Shell Spawning in App Services:** No `Process()`, shell invocations, Python interpreters, or CLI calls exist anywhere in `OverdrivePersistence`, `OverdriveGames`, or `OverdriveIntelligence`.
- **Symlink & Path Traversal Protection (`O_NOFOLLOW` + `lstat`):**
  - `FileStabilityChecker.readStableUTF8` opens with `O_NOFOLLOW` and verifies regular file status.
  - `ConfigurationTransactionService` enforces canonicalized `authorizedPathRoots` (defaulting to `[]` read-only in `OverdriveAppServices.init(applicationSupport:)`) and rejects any symlink or out-of-root target path (`verifyAuthorizedRegularFile`).
  - `SQLiteDatabase` checks `lstat` on existing database paths and rejects symlinks/non-regular files.
  - `ConfigurationTransactionService.atomicWriteVerified` writes via `O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW`, retries `EINTR` cleanly, preserves original POSIX permissions (`fchmod`), flushes via `fsync`, and atomically `rename`s only after closing.
- **SQL Injection Prevention:** All queries and writes inside `OverdriveRepository` and `OverdriveMigrations` bind parameters explicitly (`sqlite3_bind_*` with `SQLITE_TRANSIENT`); schema DDL contains zero user input.
- **Concurrent Edit & External Edit Protection:** Inode + SHA-256 pre-image checks abort `applyTransaction` before touching target configs if modified concurrently; `restoreTransaction` pauses with `.conflictDetected` if an external edit occurred post-apply unless `forceOverwriteExternalEdits == true`.
- **No Unbounded Disk Crawls or Process Interference:** `MacOSUniversalDiscoverySource` reads only explicit shallow directories (`/Applications`, `~/Applications`, Steam VDF/ACF, CrossOver/Whisky bottle folders) and never kills background apps or flushes RAM.

## 2. Open Security Consideration for Phase 5
- When `OVERDRIVE.app` adopts App Sandbox / notarization in Phase 5+, security-scoped bookmarks (`NSOpenPanel`) will be needed before supplying explicit `authorizedPathRoots` (such as Cyberpunk's sandboxed `Library/Containers/com.cdprojektred.cyberpunk/.../UserSettings.json`) to `ConfigurationTransactionService`.
