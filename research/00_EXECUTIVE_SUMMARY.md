# 00 — Executive Summary & Final Engineering Verdict

## 1. Purpose
This document summarizes the Phase 1 technical research and feasibility analysis for **OVERDRIVE**, an open-source Apple Silicon gaming optimization and performance intelligence engine. Every conclusion is backed by read-only probes (`E01`–`E13`) executed on the target Apple M5 MacBook Pro (`Mac17,2`, macOS 26.7.2) and verified external documentation (`SOURCES.md`).

---

## 2. Answers to the 12 Verdict Questions

### 1. Is OVERDRIVE technically feasible?
**Yes, within strict macOS architectural boundaries.** A native, sudoless (or minimally privileged) macOS engine can collect Apple Silicon power/energy/thermal/memory telemetry, detect active game processes, ingest frame-time logs from Metal HUD (`OSLog`) or native game benchmarks, manage reversible per-game configuration profiles, and run reproducible Performance-per-Watt benchmarks. It **cannot** act like Windows RivaTuner/MSI Afterburner (no universal arbitrary-process DX/Metal DLL injection, no GPU clock/voltage overclocking, no arbitrary core pinning).

### 2. Which features can genuinely be implemented?
- **Sudoless Hardware Telemetry:** System-wide CPU/GPU/ANE/DRAM energy & power via `IOReport` (`E11`), memory pressure/compression/swap via Mach `host_statistics64` & `sysctl` (`E09`, `E10`), thermal pressure via `ProcessInfo.thermalState` (`E09`), and Metal device capabilities via `MTLCreateSystemDefaultDevice()` (`E09`).
- **Process-Level Resource Monitoring:** User-owned process CPU time, resident/virtual memory via `libproc` (`proc_pidinfo`, `E09`).
- **Non-Invasive Frame-Time Ingestion:** Parsing `metal-HUD:` `OSLog` streams when launched with `MTL_HUD_LOGGING_ENABLED=1`, plus game-native benchmark parsers (e.g., Cyberpunk 2077 `frames.csv` and `summary.json`, `E07`).
- **Safe, Reversible Pre-Launch Optimization:** Detecting heavy user-owned background processes and offering user-approved suspension/closure; managing game config files (e.g., Cyberpunk 2077 `UserSettings.json`, `E08`) with atomic backups and rollback; configuring compatibility-layer environment variables (`MTL_HUD_ENABLED`, `D3DM_*`, DXVK HUD) at launch time.
- **Reproducible Benchmarking Engine:** Automated correlation of frame-time percentiles (Avg, Median, 1% Low, 0.1% Low) with system power (Watts), Energy-per-Frame (mJ/frame), and thermal state.

### 3. Which features require elevated privileges (`root` / `sudo`)?
- `powermetrics` CLI sampling (`E10` verified: `"powermetrics must be invoked as the superuser"`).
- `proc_pidinfo` on root-owned system daemons (`E09` verified: `errno=1` `EPERM` on PID 1).
- `renice` to negative nice values (raising priority above `0`).
- `taskpolicy` policy modifications on processes owned by other users.
- `spindump`, `fs_usage`.

### 4. Which features require private interfaces?
- **Sub-watt power & residency telemetry without root:** `libIOReport.dylib` (`IOReportCopyChannelsInGroup`, `IOReportCreateSubscription`, `IOReportCreateSamples`) is a private/undocumented Apple C library, though it works without root (`E11`).
- **SoC die temperature sensors:** `IOHIDEventSystemClient` (`E13`) and `AppleSMC` FourCC keys are private/undocumented and shift across Apple Silicon generations (M1→M5).

### 5. Which features require individual game integrations (adapters)?
- **Reading/modifying graphics settings** (resolution, MetalFX, ray tracing, crowd density, FPS cap): Requires per-game config adapters (e.g., Cyberpunk 2077's `UserSettings.json`, `E08`).
- **Real-time in-gameplay settings mutation:** Requires an official in-game mod/scripting API (e.g., Cyber Engine Tweaks on Windows—not natively available in Mac App Store Cyberpunk 2077 without modding/injection).
- **Accurate per-frame CPU/GPU frame times without Metal HUD:** Requires game-native benchmark exports (`frames.csv`, `E07`).

### 6. Which features are impossible or currently unsupported on stock macOS?
- **Universal external FPS/frame-time hooking** of arbitrary Hardened-Runtime / Mac App Store games without code injection.
- **Manual GPU core clock/voltage locking or unlocking extra GPU cores.**
- **Manual CPU core pinning** (assigning a third-party game thread strictly to specific P/Super cores—XNU scheduler only accepts QoS/tier hints).
- **Increasing physical unified memory** or bypassing Metal `recommendedMaxWorkingSetSize` (`12124 MB` on 16 GB M5).
- **Universal real-time Adaptive Gaming Mode** that dynamically changes in-game graphics quality mid-frame across arbitrary games.

### 7. What is the strongest realistic differentiator?
Existing macOS tools are either **pure hardware monitors** (`Stats`, `asitop`, `macmon`, `btop`) or **pure Windows-compatibility launchers** (`CrossOver`, `Sikarugir`, `Whisky`). **None** combine sudoless Apple Silicon power/thermal telemetry with game-specific configuration management, Metal HUD/benchmark log ingestion, and scientific **Performance-per-Watt / Energy-per-Frame** benchmarking.

### 8. What are the biggest engineering risks?
1. **Private API breakage (`IOReport` / `IOHID`):** Apple can change channel names, units, or sandbox/TCC access in future macOS releases (e.g., macOS 27+).
2. **Mac App Store Sandboxing:** `Cyberpunk2077.app` is a Mac App Store app (`_MASReceipt`, `E05`), which may restrict environment variable propagation or external file access depending on TCC/container rules.
3. **Thermal & Power Attribution:** `IOReport` reports system-wide `Energy Model` domains (`GPU`, `PCPUDTL`, `ECPUDTL`, `DRAM`), not per-process GPU watts. Background noise can skew benchmarks if not controlled.
4. **Scope Creep into Placebo Features:** Temptation to add "RAM Boost" or fake FPS estimators when real metrics are unavailable.

### 9. What should the minimum viable engine (Phase 2) contain?
A **headless Swift CLI** (`overdrive`) with:
1. `overdrive probe` — Hardware/OS capability & security self-check.
2. `overdrive telemetry` — Low-overhead `IOReport` + Mach VM + `ProcessInfo.thermalState` + `libproc` sampler (JSON/CSV output, explicit `UNAVAILABLE` for unsupported sensors).
3. `overdrive bench parse` — Cyberpunk 2077 `frames.csv` + `summary.json` + Metal HUD `OSLog` parser computing Avg/Median/1%/0.1% Low FPS, frame-time variance, and Energy-per-Frame when paired with telemetry.
4. `overdrive profile` — Read-only inspection and atomic, backup-protected pre-launch profile management for Cyberpunk 2077 `UserSettings.json`.

### 10. What features should be permanently rejected?
- "RAM Cleaner" / `purge` cache-clearing buttons (destroys macOS unified memory file cache, causing stutter).
- Killing essential macOS daemons (`WindowServer`, `mds_stores` blindly, `kernel_task`).
- Undocumented `sysctl` "gaming tweaks".
- Disabling SIP, Gatekeeper, or Signed System Volume.
- Estimating/faking FPS from display refresh rate (`120 Hz`) or screen-capture frame rates.

### 11. What evidence is still missing?
- **Live Gaming Run:** No live Cyberpunk 2077 benchmark or `MTL_HUD_LOGGING_ENABLED=1` run was executed in Phase 1 (per Phase 1 rules prohibiting game launches/stress tests without explicit approval). Thus, whether Mac App Store `Cyberpunk2077.app` honors `--env MTL_HUD_LOGGING_ENABLED=1` via `open` or `launchctl setenv` is **unverified locally** and must be tested first in Phase 2.
- **Exact `IOReport` M5 `Energy Model` unit scaling:** Channel presence is verified (`E11`), but exact Joules/mW calibration against `sudo powermetrics` requires a one-time user-approved `sudo` calibration check in Phase 2.
- **Exact `IOHIDEventSystemClient` temperature sensor keys on M5 (`T8142`):** Symbol/service enumeration (`143` services) is verified (`E13`), but exact temperature sensor matching dictionaries for M5 require a targeted read-only probe.

### 12. Should development proceed?
**CONDITIONAL GO.** Proceed to Phase 2 **only** under the headless CLI scope defined in `17_PHASE_2_IMPLEMENTATION_PLAN.md`, starting with the missing verification checks (Metal HUD env propagation on Mac App Store Cyberpunk 2077 and `IOReport` unit calibration) before building higher-level features.
