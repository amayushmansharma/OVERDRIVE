# 15 — Proposed Minimal Architecture

> [!NOTE]
> Architecture only — **not implemented** in Phase 1.

## 1. Component Overview

```text
+-------------------------------------------------------------------+
|                        overdrive CLI (Swift)                      |
+-------------------------------------------------------------------+
   |               |                 |                  |
   v               v                 v                  v
[Capability]  [Telemetry]      [Game Detector]    [Game Adapter]
[Detector]    [Collector]      (NSWorkspace +     (Cyberpunk2077
(Metal, OS,   (Mach, sysctl,    libproc args)      UserSettings +
 SIP, HUD)     ProcessInfo,                        frames.csv)
               IOReport*)           |                  |
   |               |                v                  v
   +---------------+---------> [Metric Normalizer & Session Correlator]
                                    |                  |
                                    v                  v
                         [Benchmark Recorder]   [Policy / Profile Engine]
                         (JSON/CSV + Stats)     (Atomic Backup & Rollback)
```
*\*`IOReport` is isolated behind a guarded capability check and degrades gracefully to `UNAVAILABLE` if Apple changes private symbols.*

---

## 2. Component Specifications

| Component | Responsibility | Language | Required APIs | Privileges | Failure Modes & Mitigations | Overhead | Testing Strategy |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Capability Detector** | Probe hardware (`Mac17,2`), Metal 4, `IOReport` availability, SIP, Low Power Mode | Swift | `MTLCreateSystemDefaultDevice`, `sysctl`, `ProcessInfo`, `dlopen` | None | `IOReport` missing → mark power metrics `UNAVAILABLE` | <1 ms one-shot | Unit tests with mocked capability structs |
| **Telemetry Collector** | Sample CPU/GPU/ANE/DRAM energy, CPU ticks, VM/swap, `thermalState`, battery | Swift + C shim | `host_statistics64`, `sysctl`, `ProcessInfo`, `IOReport`, `IOKit` | None | Channel missing/NaN → emit `null`/`UNAVAILABLE`, never `0` | <0.5% CPU at 1 Hz | Integration test on live Mac (10s sample) |
| **Game Process Detector** | Detect native `.app` bundles or Wine/CrossOver/Sikarugir child processes | Swift | `NSWorkspace`, `libproc` (`proc_listallpids`, `proc_pidinfo`) | None (user PIDs) | `EPERM` on root PIDs → skip silently | <0.2% CPU at 0.5 Hz | Mocked process table unit tests |
| **Metric Normalizer** | Convert raw Mach ticks/pages/energy deltas into `%`, `MB`, `Watts`, `thermalState` | Swift | Pure Swift math | None | Clock wrap / negative delta → discard sample & log warning | Negligible | Deterministic unit tests on fixture deltas |
| **Game Adapter Interface** | Read/validate/backup/write game configs & parse native benchmarks | Swift | `Foundation` (`FileManager`, `JSONSerialization`), `OSLog` | User file / TCC | Malformed JSON or TCC `EPERM` → abort & restore backup | Negligible | Golden-file tests with real `UserSettings.json` & `frames.csv` |
| **Benchmark Recorder** | Correlate frame times + telemetry; compute Avg/Median/1%/0.1% Low FPS & J/frame | Swift | `Foundation` | None | Missing FPS source → record telemetry-only with explicit flag | <0.1% CPU | Statistical accuracy unit tests against known CSVs |
| **Policy & Rollback Engine** | Pre-launch profile application, background app advisory, atomic config rollback | Swift | `FileManager.replaceItemAt`, `NSRunningApplication` | None | Crash mid-apply → `.overdrive.bak` checksum verification & restore | Negligible | Fault-injection tests for rollback integrity |
| **Optional Privileged Helper** | **Deferred.** Only if `powermetrics` calibration or `renice < 0` is strictly needed | Swift (`SMAppService`) | `SMAppService` | **Root** (user-approved) | Not needed for Phase 2 | N/A | Deferred |
