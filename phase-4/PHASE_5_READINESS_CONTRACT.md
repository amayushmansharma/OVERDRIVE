# Phase 5 Readiness Contract (Native SwiftUI Application & Packaging)

Phase 5 builds the native macOS SwiftUI desktop application and signed/packaged `.dmg` installer directly atop the Phase 4 Swift package (`OverdriveCore`, `OverdriveTelemetry`, `OverdrivePower`, `OverdriveGames`, `OverdriveBenchmark`, `OverdrivePersistence`, `OverdriveIntelligence`) without modifying core measurement invariants.

## Required Inputs Delivered by Phase 4
1. **Service Container:** `OverdriveAppServices(applicationSupport: true)` initializes WAL SQLite storage (`~/Library/Application Support/OVERDRIVE/overdrive.sqlite3`), backups directory, discovery, readiness, adapters, sessions, recommendations, and transactional config editing with zero Python/CLI dependencies.
2. **Reactive Live State:** `SessionManager.snapshotStream()` publishes immutable `SessionSnapshot` state across all 8 lifecycle states for direct SwiftUI binding.
3. **Safety Defaults:** Experimental power telemetry is disabled by default; `ConfigurationTransactionService` initializes with `authorizedPathRoots = []` until Phase 5 UI presents an `NSOpenPanel` / security-scoped permission prompt and passes explicit paths.
4. **Honest Copy Guarantees:** UI views must render `OptimizationRecommendation.confidence`, `expectedTradeOff`, and `ReadinessFinding.severity` verbatim rather than reintroducing numeric readiness scores, automatic process killers, or unverified FPS/power boost marketing claims.

## Phase 5 Scope Deferred Cleanly
- SwiftUI Views, NavigationSplitView, Menu Bar extra, App Icon & macOS Assets.
- `NSWorkspace` sleep/wake notification observers wired into `SessionManager`.
- User-guided security-scoped bookmark selection for `UserSettings.json` and future game adapters.
- Xcode `.xcodeproj` / app bundle signing, hardened runtime entitlements check (`com.apple.security.app-sandbox` compatibility vs `libproc` inspection limits), and standalone `.dmg` packaging.
