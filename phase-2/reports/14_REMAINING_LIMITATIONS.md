# 14 — Remaining Limitations

1. **Single Hardware Target Verified:** Runtime verification was conducted exclusively on `Mac17,2` (14-inch MacBook Pro, Apple M5, 16 GB, macOS 26.7.2 `25G332`). Other Apple Silicon Macs are untested.
2. **Active Gaming-Load Power Uncalibrated:** `IOReport` `--experimental-power` was cross-validated against `powermetrics` only at idle (`A-08`). Active `15–35 W` gaming calibration and Energy-per-Frame remain deferred to Phase 3.
3. **No Live FPS / Frame Times:** Excluded after A-09 `MTL_HUD_LOGGING_ENABLED` produced 0 `metal-HUD` lines on Mac App Store Cyberpunk 2077.
4. **No Direct °C, MHz, or Fan RPM:** Excluded due to unmapped `IOHID` `PMU tdie*` sensors, missing DVFS MHz tables, and undocumented `AppleSMC` fan keys.
5. **Single Game Adapter:** Only Cyberpunk 2077 (`com.cdprojektred.cyberpunk`) is supported in `OverdriveGames` and `OverdriveBenchmark`.
6. **CommandLineTools Test Invocation:** Running `swift test` without full Xcode requires passing the CommandLineTools `Testing.framework` and `lib_TestingInterop.dylib` paths (handled by `scripts/run_tests.sh`).
