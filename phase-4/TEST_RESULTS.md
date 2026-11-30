# Phase 4 Test Results

**Execution Date:** 2026-11-30 (post-final source edit)
**Commands Executed:**
- `./scripts/run_tests.sh debug` -> [swift_test_debug.log](file:///Users/ayushmansharma/Downloads/FPS/OVERDRIVE/phase-4/evidence/swift_test_debug.log)
- `./scripts/run_tests.sh release` -> [swift_test_release.log](file:///Users/ayushmansharma/Downloads/FPS/OVERDRIVE/phase-4/evidence/swift_test_release.log)

## Summary
- **Debug Build (`./scripts/run_tests.sh debug`):** **55 tests in 9 suites passed**, `0` failures, `0` skipped (`0.861 seconds`).
- **Release Build (`./scripts/run_tests.sh release`):** **55 tests in 9 suites passed**, `0` failures, `0` skipped (`0.356 seconds`).

## Suite Breakdown (9 Test Suites)

| Suite | Scope Verified | Status (Debug & Release) |
| :--- | :--- | :--- |
| `OverdriveCoreTests` | Capabilities registry, metric `null` serialization, non-finite rejection, checked unit conversions, error exit codes | Passed |
| `OverdriveTelemetryTests` | Live host CPU/memory/thermal telemetry, 32-bit/64-bit counter edge cases, `libproc` vs `getrusage(RUSAGE_SELF)` cross-check, external PID attachment | Passed |
| `OverdrivePowerTests` | Native filtered 2-channel `libIOReport.dylib` subscription, missing dylib shutdown, mJ/nJ accounting, sentinel rejection | Passed |
| `OverdriveGamesTests` | Legacy Phase 2 Cyberpunk process detection, bundle/executable verification, PID reuse (`startTimeUsec`) | Passed |
| `UniversalGameDiscoveryTests` | Valve VDF/ACF Steam parsing, Wine/CrossOver/Whisky bottle & helper disambiguation, emulator detection, custom registration/rename/forget | Passed |
| `OverdriveBenchmarkTests` | Strict CSV/JSON parsing, E3-01 r2 3060/6120 FSR3 2:1 verification, symlink `O_NOFOLLOW`, canonical config snapshots, comparator rules | Passed |
| `OverdrivePersistenceTests` | Non-destructive `v1 -> v2` migration, future schema fail-closed guard, symlink DB refusal, bounded telemetry pruning, reload | Passed |
| `OverdriveIntelligenceTests` | `SessionReadinessEngine` whole-system CPU & sustained spike filter, `ProfileAdvisor` disclosures, `ConfigurationTransactionService` safety/conflicts/recovery, service overhead test, and 14-step end-to-end integration test with fixture `.app`, config file, and real `/bin/sleep` child process | Passed |
| `OverdriveCLITests` | Real `overdrive` binary `--help`, `--version`, `doctor`, `capabilities`, telemetry JSONL, SIGINT exit `130` | Passed |

## Host CLI Read-Only Verification (`swift build -c release`)
- `./.build/release/overdrive --version` -> `overdrive 0.1.0-alpha.1` ([cli_version.txt](file:///Users/ayushmansharma/Downloads/FPS/OVERDRIVE/phase-4/evidence/cli_version.txt))
- `./.build/release/overdrive doctor` -> host `Mac17,2`, `arm64`, 10 cores, macOS `26.7.2 (Build 25G332)` ([cli_doctor.json](file:///Users/ayushmansharma/Downloads/FPS/OVERDRIVE/phase-4/evidence/cli_doctor.json))
- `./.build/release/overdrive capabilities` -> explicit enabled/unavailable matrix ([cli_capabilities.json](file:///Users/ayushmansharma/Downloads/FPS/OVERDRIVE/phase-4/evidence/cli_capabilities.json))
- `./.build/release/overdrive games detect` -> `Cyberpunk 2077 [cyberpunk2077]: installed_not_running` ([cli_games_detect.json](file:///Users/ayushmansharma/Downloads/FPS/OVERDRIVE/phase-4/evidence/cli_games_detect.json))
