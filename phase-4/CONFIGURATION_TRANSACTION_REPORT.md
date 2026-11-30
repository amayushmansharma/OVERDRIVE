# Configuration Transaction & Game Adapter Report

**Implementation:** `Sources/OverdriveIntelligence/Adapters/GameAdapter.swift` + `Transactions/ConfigurationTransactionService.swift`.

## 1. Extensible Adapter Architecture (`GameAdapter`)
- `UniversalFallbackAdapter` (`universal.generic`): Supports Tier 1 monitoring, refuses config reads/writes and built-in benchmark parsing (`OverdriveError.unsupportedCapability`).
- `Cyberpunk2077Adapter` (`cyberpunk2077`): Reads `UserSettings.json` via `CyberpunkConfigSnapshot.capture`, restricts modifications strictly to a 7-option allowlist (`MaximumFPS_OnOff` [bool], `MaximumFPS_Value` [30..240 int], `DLSS` [string list], `FSR3_FrameGeneration` [bool], `VSync` [bool], `ResolutionScaling` [string list], `DynamicResolutionScaling_TargetFPS` [30..120 int]), validates JSON syntax strictly (`StrictJSONParser.parse`), mutates only targeted options, and parses built-in benchmark runs via `BenchmarkAnalyzer.analyzeDirectory`.

## 2. Transactional Safety Pipeline (`ConfigurationTransactionService`)
`ConfigurationTransactionService` enforces a strict fail-closed contract:
1. **Plan vs. Execute Separation:** `planTransaction(...)` validates adapter capability, authorized directory roots (`authorizedPathRoots`), symlink/regular-file status (`FileStabilityChecker.readStableUTF8`), and preview diffs without modifying the target file.
2. **Explicit Approval Gate:** `applyTransaction(..., userApproved: Bool)` persists `.failedClosed` if `userApproved == false`.
3. **Closed-Game Enforcement:** `GameRunningStateChecking` (`DiscoveryGameRunningChecker`) blocks writes and restores whenever any matching process is `.running` or `.identityUncertain`.
4. **Symlink & Path Escape Guard:** Verifies every authorized root, parent directory resolution, `O_NOFOLLOW` descriptor check, and regular-file ownership.
5. **Concurrent Edit Guard:** Re-reads inode and SHA-256 right before applying (`currentMeta.inode == tx.originalFileInode && currentSHA == tx.originalSHA256`), failing closed on mismatch.
6. **Verified Backup & Atomic Swap:** Captures POSIX mode (`lstat`), atomically writes (`open(..., O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW)`, `write` with `EINTR` retry, `fchmod`, `fsync`, `close`, `rename`) the backup and verifies its SHA-256 against `originalSHA256` before touching the target file.
7. **Post-Write Diff & Auto-Rollback:** Parses resulting file via adapter and checks that only targeted options changed; rolls back automatically if anything unexpected mutated.
8. **Conflict-Safe Restoration & Crash Recovery:** `restoreTransaction` verifies backup checksums, checks live SHA-256 against `resultingSHA256`, pauses with `.conflictDetected` if an external edit occurred (unless `forceOverwriteExternalEdits == true`), supports idempotent repeated restores, and `recoverInterruptedTransactions()` reconciles `.applying` / `.restoring` SQLite journal rows on startup.
