# 17 — Phase 2 Implementation Plan (Headless CLI Engine)

**Scope:** Build a minimal, verified, headless Swift CLI (`overdrive`) with zero UI, zero placebo tweaks, and strict test coverage. **Do not start until user approves Phase 2.**

---

## Milestone 0: Live Verification Gates (Prerequisites)
1. **Verify `IOReport` M5 Watt Calibration:** Run a 5-second user-approved `sudo powermetrics` vs `IOReport` `Energy Model` comparison to confirm exact mW/Joules scaling on Apple M5 (`T8142`).
2. **Verify Metal HUD `OSLog` on Mac App Store Cyberpunk 2077:** Test whether `launchctl setenv MTL_HUD_ENABLED 1` + `MTL_HUD_LOGGING_ENABLED 1` emits `metal-HUD:` lines to `log stream` for `/Applications/Cyberpunk2077.app`.

---

## Milestone 1: Core Swift Package & Capability Probe (`overdrive probe`)
- **Prerequisites:** macOS 26+, Swift 6.3+ (`E01`).
- **Acceptance Criteria:** Outputs JSON/human-readable report of SoC model, core counts (`4S+6E`), Metal 4/RT/memory budget, display modes, SIP/Gatekeeper status, Low Power Mode, and `IOReport` availability.
- **Verification:** Exit code `0`; values match `E01`/`E09`.
- **Failure Conditions:** Crashes on missing `IOReport` symbols; reports fake sensor values.
- **Permissions:** None. | **Complexity:** Low. | **Essential:** Yes.

## Milestone 2: Low-Overhead Telemetry Collector (`overdrive telemetry`)
- **Prerequisites:** Milestone 0 & 1.
- **Acceptance Criteria:** Samples at 1 Hz (`--interval`, `--duration`, `--format json|csv`) with `<0.5%` self-CPU overhead; collects CPU %, VM/compression/swap, `thermalState`, `IOReport` CPU/GPU/DRAM Watts (if calibrated), and optional `--pid` `libproc` stats. Explicitly outputs `UNAVAILABLE` for unsupported metrics.
- **Verification:** 30-second run verified against `Activity Monitor` / `vm_stat`; unit tests on normalizer deltas.
- **Permissions:** None. | **Complexity:** Medium. | **Essential:** Yes.

## Milestone 3: Game Detector & Benchmark Parser (`overdrive bench parse`)
- **Prerequisites:** Milestone 2.
- **Acceptance Criteria:** Parses Cyberpunk 2077 `frames.csv` + `summary.json` (`E07`) and optional `metal-HUD:` `OSLog` capture; computes Avg FPS, Median FPS, 1% Low, 0.1% Low, Frame-Time StdDev, Stutter Count, and (when paired with telemetry) Avg Watts, FPS/W, and mJ/frame.
- **Verification:** Golden-file unit test against `E07` (`benchmark_2026-11-15_15-09-42`) verifying exact math.
- **Permissions:** None (read-only). | **Complexity:** Low-Medium. | **Essential:** Yes.

## Milestone 4: Safe Profile & Rollback Manager (`overdrive profile`)
- **Prerequisites:** Milestone 3.
- **Acceptance Criteria:** Reads Cyberpunk 2077 `UserSettings.json` (`E08`), creates SHA-256 verified `.overdrive.bak` before any edit, refuses to edit while `Cyberpunk2077` PID is running, supports atomic `apply` and `rollback`, and detects heavy background apps (`>500 MB` RAM or `>5%` CPU) as advisory-only.
- **Verification:** Automated tests for backup creation, refusal while process active, and byte-identical rollback.
- **Permissions:** User container read/write (handle TCC `EPERM` cleanly). | **Complexity:** Medium. | **Essential:** Optional/Phase 2.2.
