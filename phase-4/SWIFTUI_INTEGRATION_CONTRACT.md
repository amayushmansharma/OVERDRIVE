# SwiftUI Integration Contract (Phase 5/6)

**Implementation:** `Sources/OverdriveIntelligence/Services/OverdriveAppServices.swift`.

## 1. Single Native Dependency Container
Phase 5 (`OVERDRIVE.app` SwiftUI UI) imports `OverdriveIntelligence`, `OverdriveGames`, `OverdrivePersistence`, `OverdriveBenchmark`, `OverdriveTelemetry`, and `OverdriveCore`, instantiating:
```swift
let services = try OverdriveAppServices(applicationSupport: true)
```
Zero CLI processes or Python interpreters are launched by any service.

## 2. Exposed Services & Consumption Patterns

| Property | Type | SwiftUI Usage |
| :--- | :--- | :--- |
| `services.capabilityService` | `CapabilityServicing` (`NativeCapabilityService`) | System Diagnostics view: `hostProfile()`, `evaluateCapabilities(experimentalPowerEnabled:)` |
| `services.gameLibraryService` | `actor NativeGameLibraryService` | Library sidebar & Add Game sheet: `refreshCatalog()`, `registerApplicationBundle(at:customName:)`, `registerRunningProcess(_:customName:)`, `renameCustomEntry(...)`, `forgetCustomEntry(...)`, `selectableRunningProcesses()` |
| `services.sessionManager` | `actor SessionManager` | Live Monitor & Dashboard: `for await snapshot in await services.sessionManager.snapshotStream()` yielding `SessionSnapshot` (`state`, `selectedGame`, `elapsedSeconds`, `sampleCount`, `latestTelemetry`, `latestReadiness`, `recentTelemetryHistory`), `startSession(...)`, `endSession(...)`, `checkAndRecoverInterruptedSessions()`, sleep/wake notifications |
| `services.readinessService` | `actor SessionReadinessEngine` | Pre-Game Readiness view: `assess(telemetry:selectedGame:experimentalPowerEnabled:...)` returning `SessionReadinessAssessment` |
| `services.benchmarkService` | `actor NativeBenchmarkService` | Benchmarks & Comparisons view: `importBenchmark(...)`, `compareImportedBenchmarks(...)`, `listBenchmarks()`, `listComparisons()` |
| `services.recommendationService` | `actor NativeRecommendationService` | Optimize / Profiles tab: `availableProfiles(for:)`, `generateRecommendations(...)`, `recordDecision(_:decision:)` |
| `services.configurationService` | `actor ConfigurationTransactionService` | Safe Optimization Sheet: **must** explicitly inject user-selected `authorizedPathRoots` (read-only `[]` by default); runs `planTransaction(...)`, awaits explicit UI approval (`applyTransaction(..., userApproved: true)`), `restoreTransaction(...)`, and startup `recoverInterruptedTransactions()` |
| `services.repository` | `actor OverdriveRepository` | History, Preferences, Profiles & Backup Audit queries (`listSessions`, `listTelemetryPoints`, `loadPreferences`, `savePreferences`, `listTransactions`, `listRestorations`) |

## 3. Startup Sequence Expected from Phase 5 App
1. Initialize `OverdriveAppServices(applicationSupport: true)` on launch.
2. Call `try await services.sessionManager.checkAndRecoverInterruptedSessions()` and `try await services.configurationService.recoverInterruptedTransactions()`.
3. Call `try await services.gameLibraryService.refreshCatalog()` to merge verified, Steam, Wine/emulator, MAS game, and custom entries.
4. Subscribe a SwiftUI `@Observable` / `ObservableObject` view model via `Task` to `services.sessionManager.snapshotStream()`, forwarding `NSWorkspace` will-sleep/did-wake notifications to `sessionManager`.
