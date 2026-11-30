# Session Management Report

**Implementation:** `Sources/OverdriveIntelligence/Sessions/SessionManager.swift`.

## 1. Lifecycle State Machine (`SessionLifecycleState`)
`SessionManager` is a Swift 6 `actor` emitting immutable `SessionSnapshot` updates via `AsyncStream<SessionSnapshot>` (`snapshotStream()`) directly consumable by SwiftUI state containers:
- `.idle` -> `.gameDetected` (unambiguous single match via `scanForRunningGames()`)
- `.preparingSession` -> `.sessionActive` (`startSession(for:experimentalPower:configFingerprint:startBackgroundLoop:)`)
- `.sessionEnding` -> `.sessionComplete` (explicit stop or observed clean target process exit)
- `.interrupted` (replaced session, system sleep, or observed target PID reuse / start timestamp mismatch)
- `.recoveryRequired` (`checkAndRecoverInterruptedSessions()` reconciles any stale `active` SQLite sessions remaining after an unexpected OVERDRIVE termination into `.crashedOrRecovered`).

## 2. Safeguards Implemented
- **Ambiguity Prevention:** `scanForRunningGames()` will not auto-start a monitoring session if multiple candidate games or `.identityUncertain` translation wrappers/emulators are running simultaneously; it requires explicit user selection.
- **PID Reuse Protection:** On every sample (`collectSingleSample()`), `SessionManager` compares live `UniversalProcessIdentity` against the starting identity (`matchesProcess(_:)`, comparing PID + `startTimeSec` + `startTimeUsec`) and transitions cleanly to `.interrupted` on mismatch rather than silently attributing another process.
- **Sleep/Wake Awareness:** `handleSystemWillSleep()` and `handleSystemDidWake()` annotate session warnings with timestamps and suppress false missed-deadline counts across host sleep intervals (`pendingSleepWake`).
- **Telemetry Cadence & Bounded Retention:** Reuses `SamplingCoordinator` at `1000 ms` (`1 Hz`) default interval, keeps an in-memory bounded ring buffer (`maxHistorySamples`, default `3600`), and persists bounded `PersistedTelemetryPoint` batches to `OverdriveRepository` (`appendTelemetryPoints(..., maxPointsPerSession:)`). Experimental power telemetry remains `false` unless explicitly opted in.

## 3. Verified Execution
- Exercised end-to-end with a real child `/bin/sleep` process, real `libproc` PID attachment (`od_read_process_bsdinfo`), live telemetry capture, SQLite persistence, and termination in `OverdriveIntelligenceTests.endToEnd14StepIntegration`.
- Verified over 10 consecutive 1 Hz host cycles in `phase4_probe` with `0` missed deadlines (`median 0.295 ms`, `max 0.409 ms` per collection cycle).
