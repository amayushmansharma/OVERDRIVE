# OVERDRIVE Phase 4 Architecture

## 1. Design Principle
Phase 4 decouples OVERDRIVE completely from Cyberpunk 2077 lock-in, Python harnesses, and CLI shelling. All runtime capabilities compile cleanly as Swift 6 libraries (`swift-tools-version: 6.0`, `.macOS(.v14)`) with strict Sendable/actor isolation and zero third-party packages.

## 2. Module Dependency Graph

```
OverdriveCLI
   └── OverdriveIntelligence (SessionManager, SessionReadinessEngine, ProfileAdvisor,
                              GameAdapter, ConfigurationTransactionService, OverdriveAppServices)
         ├── OverdrivePersistence (libsqlite3 WAL, OverdriveMigrations, OverdriveRepository)
         ├── OverdriveBenchmark   (StrictCSVParser, BenchmarkAnalyzer, BenchmarkComparator, CyberpunkConfigSnapshot)
         ├── OverdriveGames       (UniversalGameDiscoveryService, ValveVDFParser, GameRegistry, GameDetector)
         ├── OverdriveTelemetry   (SamplingCoordinator, CPU/Memory/Thermal/Process providers)
         ├── OverdrivePower       (OptionalTelemetryProvider, IOReportPowerProvider [opt-in experimental])
         ├── OverdriveCore        (CapabilityRegistry, MetricModels, OverdriveError, SafeJSON, OverdriveClock)
         └── OverdriveNativeBridge (C/Darwin mach/libproc/rusage/IOKit.ps)
```

## 3. Native System & Platform Integrations
- **Telemetry & Process Identity:** Darwin `host_processor_info`, `host_statistics64`, `proc_pid_rusage`, `proc_pidinfo(PROC_PIDTASKALLINFO / PROC_PIDTBSDINFO)`, `proc_pidpath`, and `proc_listallpids` wrapped in `OverdriveNativeBridge`.
- **Power Source (Public API):** `IOKit/ps/IOPowerSources.h` (`IOPSCopyPowerSourcesInfo`, `IOPSCopyPowerSourcesList`, `IOPSGetPowerSourceDescription`) exposed via `od_read_power_source_info(od_power_source_t *)` in `NativeBridge.c`. Reports AC attachment, battery presence, charging state, and capacity percentage without private APIs.
- **Thermal & Low Power Mode:** `Foundation.ProcessInfo.thermalState` (`nominal`, `fair`, `serious`, `critical`) and `ProcessInfo.isLowPowerModeEnabled`.
- **Local Storage:** System `libsqlite3` (`SQLite3` module) storing structured WAL-mode data under `~/Library/Application Support/OVERDRIVE/overdrive.sqlite3`.
- **GUI Framework Separation:** Pure non-UI targets (`AppKit` used solely for `NSWorkspace.shared` read-only application/process queries inside `MacOSUniversalDiscoverySource`). SwiftUI Views belong to future Phase 5.

## 4. Universal Product Boundary
Every feature operates cleanly on a universal `UniversalGameIdentity`:
1. **Tier 1 (Universal — All Games):** Discovery/registration, PID & PID-reuse tracking, 1 Hz CPU/Memory/Thermal/AC-power telemetry, `SessionReadinessEngine`, `SessionManager`, and persistent history.
2. **Tier 2 (Adapter-Verified — Currently `Cyberpunk2077Adapter`):** Settings snapshot (`CyberpunkConfigSnapshot`), allowlisted safe edits via `ConfigurationTransactionService`, and built-in benchmark CSV/JSON parsing with 2:1 Frame Generation accounting (`BenchmarkAnalyzer`).
3. **Unsupported Games:** `UniversalFallbackAdapter` preserves Tier 1 functionality while failing closed on adapter-only actions (`OverdriveError.unsupportedCapability`).
