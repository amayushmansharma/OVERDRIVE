# OVERDRIVE — Universal Apple Silicon Gaming Optimization Engine (Phase 4)

**OVERDRIVE** is a native ARM64 macOS gaming intelligence, telemetry, readiness, session-management, and safe reversible optimization engine written in **Swift 6** with **Swift Package Manager** and **zero third-party dependencies**.

> [!NOTE]
> **Development Status:** Phase 4 Complete — Universal Consumer Engine & Services Ready for SwiftUI Integration (Phase 5/6). There is still **no SwiftUI GUI** in this phase; all capabilities are exposed as native Swift libraries and services (`OverdriveAppServices`) plus the headless `overdrive` CLI.

## Core Architecture (Zero Python / Zero Subprocess Dependencies)

| Package Product | Responsibility |
| :--- | :--- |
| `OverdriveNativeBridge` | C/Darwin bindings for CPU ticks, Mach VM, `libproc` process metrics & PID listing, `CLOCK_UPTIME_RAW`, and public `IOKit.ps` (`IOPowerSources`) AC/battery status. |
| `OverdriveCore` | Structured `OverdriveError`, capability registry (`CapabilityRegistry`), bounded numeric validation, monotonic timestamps (`OverdriveClock`), and `SafeJSON`. |
| `OverdriveTelemetry` | Sudoless 1 Hz hardware telemetry coordinator (`SamplingCoordinator`) covering CPU %, per-core %, unified memory pressure/swap, `ProcessInfo.thermalState`, and process tracking. |
| `OverdrivePower` | Opt-in experimental `libIOReport.dylib` Energy Model power provider (disabled by default; strictly bounded by host validation metadata). |
| `OverdriveGames` | Universal multi-runtime game discovery (`UniversalGameDiscoveryService`): native apps, Mac App Store, Steam (`libraryfolders.vdf` + `appmanifest_*.acf`), Wine/CrossOver/Whisky bottles & wrappers, emulators (PCSX2, RPCS3, Dolphin, Ryujinx, RetroArch), custom `.app`/process registration, and PID-reuse checks. |
| `OverdriveBenchmark` | Strict CSV/JSON benchmark parser & comparator supporting 2:1 FSR3 Frame Generation accounting (`rendered` vs `presentation` FPS) and canonical config hashing. |
| `OverdrivePersistence` | Local `libsqlite3` (`OverdriveRepository`) stored under Application Support with WAL mode, versioned non-destructive migrations (`v1 -> v2`), and bounded telemetry pruning. |
| `OverdriveIntelligence` | SwiftUI-ready consumer engine: `SessionManager`, `SessionReadinessEngine`, `ProfileAdvisor`, `GameAdapter` (`UniversalFallbackAdapter`, `Cyberpunk2077Adapter`), `ConfigurationTransactionService`, and `OverdriveAppServices`. |
| `overdrive` CLI | Headless diagnostic & measurement executable (`doctor`, `capabilities`, `games detect`, `telemetry`, `bench`). |

## What OVERDRIVE Does & Does NOT Do

- **Universal Monitoring & Readiness:** Works for any installed or running game — native, Steam, Wine/CrossOver/Whisky, emulators, or user-added `.app`/process — with whole-system CPU contention breakdowns, thermal pressure advisories, AC/Low Power Mode checks, and memory pressure diagnostics.
- **No Placebo Features:** Never kills background processes, purges unified memory, fabricates numerical readiness scores, claims unproven FPS/power gains, or spawns Python/CLI helpers from app services.
- **No Live FPS Hook / Private Thermals:** Live external FPS/frame-time hooking, CPU/GPU °C temperature, MHz clocks, and Fan RPM remain explicitly marked unsupported on macOS.
- **Safe Reversible Optimization:** Verified adapters (currently `Cyberpunk2077Adapter`) enforce a strict allowlist, explicit user approval, closed-game verification, `O_NOFOLLOW` symlink rejection, inode + SHA-256 concurrent-edit checks, POSIX permission preservation, atomic temp+`fsync`+rename writes, verified backups, external-edit conflict detection on restore, and SQLite crash-recovery journaling.

## Build & Test (Command Line Tools without Full Xcode)

```bash
cd /Users/ayushmansharma/Downloads/FPS/OVERDRIVE
./scripts/run_tests.sh debug
./scripts/run_tests.sh release
swift build -c release
./.build/release/overdrive doctor
```

Verified on host `Mac17,2` (Apple M5, 16 GB, macOS 26.7.2 Build `25G332`): **55/55 tests pass across 9 suites** (`0.861s` debug, `0.356s` release).

See [phase-4/ARCHITECTURE.md](file:///Users/ayushmansharma/Downloads/FPS/OVERDRIVE/phase-4/ARCHITECTURE.md) and [phase-4/FINAL_ENGINEERING_VERDICT.md](file:///Users/ayushmansharma/Downloads/FPS/OVERDRIVE/phase-4/FINAL_ENGINEERING_VERDICT.md) for full Phase 4 documentation.
