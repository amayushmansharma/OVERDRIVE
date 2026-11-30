# 15 — Optimization Mechanism Audit

## 1. Signal & Process Control Clarification (Concern G)
Phase 1 (`06_OPTIMIZATION_MECHANISMS.md`) conflated quitting and pausing:
- **`NSRunningApplication.terminate()` / `SIGTERM`:** Requests graceful application shutdown (can prompt for unsaved work; exits process).
- **`SIGKILL`:** Immediate non-catchable termination (risks data loss; **never** automate).
- **`SIGSTOP` / `SIGCONT`:** Pauses/resumes process execution in RAM without freeing memory (risks IPC/audio/network timeouts on modern macOS apps; **avoid**).
- **`taskpolicy -b` (`PRIO_DARWIN_BG`):** Throttles CPU/I/O priority and shifts threads to Efficiency cores without killing or freezing the app. Reversible via `taskpolicy -B`.

## 2. Re-evaluated Mechanism Classifications

| Mechanism | Audit Classification | Notes & Corrections |
| :--- | :--- | :--- |
| **Game-specific config tuning (`UserSettings.json`)** | **GAME-SPECIFIC / SAFE** | Highest real impact; requires game closed + atomic backup (`11_GAME_CONFIGURATION_AUDIT.md`). |
| **Frame-rate capping (`MaximumFPS_Value`)** | **GAME-SPECIFIC / SAFE** | Reduces GPU load/heat; trades peak FPS for efficiency. |
| **User-approved closure of heavy background apps** | **USER ACTION REQUIRED** | Frees UMA pages on 16 GB Mac; must use `NSRunningApplication.terminate()`, never `SIGKILL`. |
| **`taskpolicy -b` background throttling** | **EXPERIMENTAL** | Safer than `SIGSTOP`, but needs controlled benchmark to prove 1% low benefit. |
| **Display refresh rate alignment (`CGConfigureDisplayWithDisplayMode`)** | **EXPERIMENTAL** | Confounded with VSync/ProMotion behavior; requires controlled pacing test. |
| **Low Power Mode detection (advisory)** | **SAFE (Advisory Only)** | Phase 1's *"30–50% perf cap"* claim is **REJECTED** (zero local evidence); warn user of LPM state without fabricating a percentage. |
| **macOS Game Mode** | **SAFE (OS-Managed)** | Automatic in fullscreen; cannot be isolated cleanly from windowed compositor differences (`17_REVISED_BENCHMARK_METHODOLOGY.md`). |
| **RAM `purge`, `renice < 0`, kexts, GPU OC, core unlocking, `sysctl` tweaks** | **REJECTED** | Placebo, privileged, or impossible on Apple Silicon. |
