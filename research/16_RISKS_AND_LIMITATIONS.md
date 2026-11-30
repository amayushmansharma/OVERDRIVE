# 16 — Risks, Limitations & Unknowns

## 1. Technical Risks
1. **`libIOReport.dylib` Private API Instability (High Impact / Medium Likelihood):** Apple can rename `Energy Model` channels, change unit scaling, or restrict `IOReportCreateSubscription` in future macOS releases. *Mitigation:* Isolate behind a strict capability probe and fail gracefully to `UNAVAILABLE`.
2. **Mac App Store Sandboxing & `MTL_HUD_LOGGING_ENABLED` (Medium Impact / Medium Likelihood):** `Cyberpunk2077.app` is a Mac App Store app (`E05`). LaunchServices may strip `--env` variables passed via `open` for sandboxed apps. *Mitigation:* Test explicitly as Milestone 0 of Phase 2 (`launchctl setenv` vs `open --env`).
3. **System-Wide Power Attribution Noise (Medium Impact / High Likelihood):** `IOReport` `Energy Model` measures total SoC GPU/CPU/DRAM energy, not per-process energy. Background indexing (`mds_stores`), browsers, or downloads will inflate measured Watts. *Mitigation:* Strict pre-benchmark background process checks (`13_BENCHMARK_METHODOLOGY.md`).
4. **M5 Thermal Sensor Key Drift (Low Impact / High Likelihood):** `IOHIDEventSystemClient` / `AppleSMC` temperature keys shift across M1–M5. *Mitigation:* Rely on public `ProcessInfo.thermalState` as primary thermal signal; treat raw °C as experimental/optional.

## 2. Fundamental Platform Limitations (Cannot Be Engineered Around)
- **No Universal External FPS Hook:** Unprivileged apps cannot read frame times of arbitrary Hardened-Runtime games without Metal HUD opt-in or game-native exports.
- **No Per-Process GPU Utilization or GPU Clock Control:** Not exposed by macOS user-space APIs.
- **No Core Pinning:** XNU scheduler controls Super/Efficiency core placement.
- **No Universal Real-Time In-Game Quality Scaling:** Requires in-game engine support (like Cyberpunk's built-in DRS).
