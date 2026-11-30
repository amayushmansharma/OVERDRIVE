# Session Readiness Engine Report

**Implementation:** `Sources/OverdriveIntelligence/Readiness/SessionReadinessEngine.swift` + `od_read_power_source_info` (`NativeBridge.c`).

## 1. Evidence-Based Design (No Placebo Mechanisms)
`SessionReadinessEngine` is strictly read-only:
- Does **not** compute artificial numerical "readiness scores" (0–100 grades).
- Does **not** kill background processes or trigger memory purge/cleaner routines.
- Evaluates deterministic findings (`ReadinessFinding` with `nominal`, `advisory`, `warning`, `urgent` severities) grounded in host signals and Phase 3 empirical findings:
  - **Thermal State (`Foundation.ProcessInfo.thermalState`):** `nominal` (no warning), `fair` (`advisory`), `serious` (`warning`), `critical` (`urgent`). In Phase 3 (`E3-03_r3`), only sustained elevated thermal state degraded stability cleanly.
  - **Power & AC Source (`IOKit.ps` + `ProcessInfo.isLowPowerModeEnabled`):** Public `IOPSCopyPowerSourcesInfo` reports `acAttached`, `hasBattery`, `isCharging`, `batteryPercent`, `sourceType`. Running on battery emits `advisory`; active Low Power Mode emits `warning`.
  - **Memory Pressure & Swap:** Categorized strictly from macOS `kern.memorystatus_vm_pressure_level` (`normal`, `warn` -> informational `advisory` referencing E3-02/E3-03 where `warn` occurred cleanly at 16 GB without FPS loss, `critical` -> `warning`). Never triggers simplistic "low free RAM" scares.
  - **Whole-System CPU Contention (`BackgroundResourceSummary`):** All process CPU percentages are normalized to `% of total logical CPU capacity` (`dtNs * Double(logicalCPUs)`), matching `cpu.utilization.system` units instead of subtracting incompatible per-core percentages. Partitioned cleanly into:
    - `selectedGameCPUPercent`
    - `associatedProcessesCPUPercent`
    - `overdriveSelfCPUPercent`
    - `unrelatedAppsCPUPercent` (with top unrelated items >= 0.5% listed)
    - `systemRemainderCPUPercent` (`max(0, systemTotal - summedBuckets)`)
  - **Sustained Spike Suppression:** Unrelated background CPU contention (`>= 20.0%` total capacity) triggers `background_cpu.substantial` (`warning`) **only** when observed across `>= 2` sustained samples (`sustainedCount >= 2`), filtering out transient 1-sample bursts. (Confirmed during test debugging where a `< 2` guard was caught and fixed.)
  - **Host Validation & Capabilities Disclosure:** Clearly flags unvalidated power hosts (when `experimentalPowerEnabled == true` outside `Mac17,2` build `25G332`) and partial telemetry exclusions (`capabilities.partial`).

## 2. Live Host Sample (`Mac17,2`, 2026-11-30)
Captured in [host_readiness_sample.json](file:///Users/ayushmansharma/Downloads/FPS/OVERDRIVE/phase-4/evidence/host_readiness_sample.json):
- `powerSource`: `acAttached: true`, `hasBattery: true`, `batteryPercent: 90`, `sourceType: "AC Power"`.
- `thermalState`: `"nominal"`, `lowPowerModeEnabled`: `false`, `memoryPressureLevel`: `"normal"`, `powerMonitoringValidatedOnHost`: `true`.
- `backgroundResources`: `logicalCPUs: 10`, `systemTotalCPUPercent: 21.09%`, `overdriveSelfCPUPercent: 0.060%`, `unrelatedAppsCPUPercent: 0.001%`.
- `overallSeverity`: `"advisory"` (`capabilities.partial` disclosing excluded live FPS / temperature / MHz / fan / config write limits).
