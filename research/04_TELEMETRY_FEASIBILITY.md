# 04 — Hardware Telemetry Feasibility Matrix

Every metric below is classified strictly using one of the required statuses:
`VERIFIED — PUBLIC API` | `VERIFIED — PRIVILEGED INTERFACE` | `VERIFIED — PRIVATE INTERFACE` | `GAME INTEGRATION REQUIRED` | `DOCUMENTED — NOT LOCALLY VERIFIED` | `EXPERIMENTAL` | `UNAVAILABLE` | `UNKNOWN`

---

## 1. CPU Telemetry

| Metric Name | Proposed Data Source | Public / Private | Scope | Required Permissions | Expected Overhead | Supported macOS | Accuracy Limitations | Verification Status | Production Suitability | Recommended Fallback |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Overall CPU utilization** | `host_statistics64(HOST_CPU_LOAD_INFO)` | Public | System-wide | None | Negligible (<0.05%) | macOS 10.6+ | Delta between samples | `VERIFIED — PUBLIC API` | **High** | N/A |
| **Per-core utilization** | `host_processor_info(PROCESSOR_CPU_LOAD_INFO)` | Public | System-wide (per core) | None | Negligible | macOS 10.6+ | Core IDs map to P/E clusters via sysctl | `DOCUMENTED — NOT LOCALLY VERIFIED` | **High** | Overall CPU utilization |
| **Per-process CPU utilization** | `libproc` (`proc_pidinfo(PROC_PIDTASKINFO)`) | Public | Process-specific | None (same-user PIDs); Root for other users (`E09`) | Low (<0.2% at 1 Hz) | macOS 10.6+ | `EPERM` on root daemons | `VERIFIED — PUBLIC API` | **High** | `ps` (CLI fallback) |
| **Performance-core utilization** | `IOReport` (`CPU Stats` residency) | Private | Cluster-wide | None (`E11`) | Low | macOS 11+ (Apple Silicon) | Cluster residency, not per-PID | `VERIFIED — PRIVATE INTERFACE` | **Medium** | `host_processor_info` |
| **Efficiency-core utilization** | `IOReport` (`CPU Stats` residency) | Private | Cluster-wide | None (`E11`) | Low | macOS 11+ (Apple Silicon) | Cluster residency, not per-PID | `VERIFIED — PRIVATE INTERFACE` | **Medium** | `host_processor_info` |
| **CPU frequency** | `IOReport` (`CPU Stats` P-state) / `powermetrics` | Private / Privileged | Cluster-wide | `IOReport`: None; `powermetrics`: Root (`E10`) | Low (`IOReport`) | macOS 11+ | DVFS weighted average over interval | `VERIFIED — PRIVATE INTERFACE` | **Medium** | Report `UNAVAILABLE` if uncalibrated |
| **CPU power consumption** | `IOReport` (`Energy Model` `PCPUDTL`/`ECPUDTL`, `E04`, `E11`) | Private | System-wide SoC | None (`E11`) | Low | macOS 11+ | Needs unit calibration vs `powermetrics` | `VERIFIED — PRIVATE INTERFACE` | **Medium** | `powermetrics` (user-approved sudo) |
| **CPU temperature** | `IOHIDEventSystemClient` (`E13`) / `AppleSMC` | Private | SoC thermal diodes | None (read) | Low-Mod | Chip-specific | Sensor keys shift M1→M5 | `EXPERIMENTAL` | **Low** | `ProcessInfo.thermalState` |
| **CPU thermal throttling indicators** | `ProcessInfo.thermalState` (`E09`) + `IOReport` freq drop | Public + Private | System-wide | None | Negligible | macOS 10.10.3+ | Coarse 4-state enum (`0`–`3`) | `VERIFIED — PUBLIC API` | **High** | N/A |

---

## 2. GPU Telemetry

| Metric Name | Proposed Data Source | Public / Private | Scope | Required Permissions | Expected Overhead | Supported macOS | Accuracy Limitations | Verification Status | Production Suitability | Recommended Fallback |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Overall GPU utilization** | `IOReport` (`GPU Stats`, `E11`) / `IOAccelerator` `PerformanceStatistics` | Private | System-wide | None | Low | macOS 11+ | Active residency %, not shader occupancy | `VERIFIED — PRIVATE INTERFACE` | **High** | Report `UNAVAILABLE` |
| **Per-process GPU utilization** | N/A externally (Instruments / `MTL_HUD` only) | N/A | Process-specific | Entitlements / SIP | N/A | N/A | Not exposed to external user-space apps | `UNAVAILABLE` | **Unusable** | System-wide GPU utilization |
| **GPU frequency** | `IOReport` (`GPU Stats` P-state) / `powermetrics` | Private / Privileged | System-wide | `IOReport`: None; `powermetrics`: Root | Low | macOS 11+ | Weighted P-state residency | `VERIFIED — PRIVATE INTERFACE` | **Medium** | Report `UNAVAILABLE` |
| **GPU power consumption** | `IOReport` (`Energy Model` `GPU`, `E04`, `E11`) | Private | System-wide | None (`E11`) | Low | macOS 11+ | Needs Joules/mW calibration | `VERIFIED — PRIVATE INTERFACE` | **Medium** | `powermetrics` (sudo) |
| **GPU temperature** | `IOHIDEventSystemClient` / `AppleSMC` | Private | SoC GPU diodes | None (read) | Low-Mod | Chip-specific | Keys shift across M-series | `EXPERIMENTAL` | **Low** | `ProcessInfo.thermalState` |
| **GPU memory allocation** | `MTLDevice.currentAllocatedSize` (own proc only, `E09`); `IOAccelerator` `Alloc system memory` | Public (own) / Private (sys) | Own proc / System-wide | None | Low | macOS 10.13+ | Cannot isolate arbitrary game's GPU VRAM | `VERIFIED — PUBLIC API` | **Medium** | Process `phys_footprint` via `libproc` |
| **GPU execution time** | `MTL_HUD_LOGGING_ENABLED=1` (`OSLog`) / Game benchmark | Public (HUD opt-in) | Process-specific | Launch env var | Low | macOS 13+ | Requires HUD enabled at game launch | `GAME INTEGRATION REQUIRED` | **Medium** | Game benchmark export (`E07`) |
| **GPU performance counters** | `MTLDevice.counterSets` (`E09`) | Public | Own process only | Entitlements for full counters | High | macOS 11+ | Only `timestamp` exposed on M5 (`E09`) | `UNAVAILABLE` | **Unusable** | Instruments / Metal System Trace |
| **GPU thermal throttling indicators** | `ProcessInfo.thermalState` + GPU freq drop | Public + Private | System-wide | None | Negligible | macOS 11+ | Indirect inference from freq + thermalState | `VERIFIED — PUBLIC API` | **Medium** | `ProcessInfo.thermalState` |

---

## 3. Memory Telemetry

| Metric Name | Proposed Data Source | Public / Private | Scope | Required Permissions | Expected Overhead | Supported macOS | Accuracy Limitations | Verification Status | Production Suitability | Recommended Fallback |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Total unified memory** | `ProcessInfo.physicalMemory` / `sysctl hw.memsize` (`E01`, `E09`) | Public | System-wide | None | Negligible | All | Exact (`17179869184` B = 16 GB) | `VERIFIED — PUBLIC API` | **High** | N/A |
| **Available / Used memory** | `host_statistics64(HOST_VM_INFO64)` (`E09`, `E10`) | Public | System-wide | None | Negligible | macOS 10.6+ | "Used" is nuanced (app + wired + compressed) | `VERIFIED — PUBLIC API` | **High** | `vm_stat` |
| **Memory pressure** | `sysctl kern.memorystatus_vm_pressure_level` (`E10`) + `DispatchSource` | Public | System-wide | None | Negligible | macOS 10.9+ | Coarse levels (`1`=normal, `2`=warn, `4`=crit) | `VERIFIED — PUBLIC API` | **High** | N/A |
| **Compressed memory** | `host_statistics64` (`compressor_page_count * 16384`, `E09`, `E10`) | Public | System-wide | None | Negligible | macOS 10.9+ | Exact page count | `VERIFIED — PUBLIC API` | **High** | `vm_stat` |
| **Swap usage** | `sysctl vm.swapusage` (`E10`) | Public | System-wide | None | Negligible | All | Exact (`total`, `used`, `free`) | `VERIFIED — PUBLIC API` | **High** | N/A |
| **Per-process resident memory** | `libproc` (`proc_pidinfo` `pti_resident_size` / `proc_pid_rusage` `ri_phys_footprint`, `E09`) | Public | Process-specific | None (same-user PIDs) | Low | macOS 10.9+ | `phys_footprint` matches Activity Monitor better than RSS | `VERIFIED — PUBLIC API` | **High** | `ps -o rss` |
| **Per-process virtual memory** | `libproc` (`proc_pidinfo` `pti_virtual_size`, `E09`) | Public | Process-specific | None (same-user PIDs) | Low | macOS 10.6+ | Virtual address space != physical RAM | `VERIFIED — PUBLIC API` | **High** | `ps -o vsz` |
| **GPU-related memory allocation** | `MTLDevice.recommendedMaxWorkingSetSize` (`12124 MB`, `E09`); Game logs (`E07`) | Public (budget) / Game (actual) | Device budget / Game | None | Negligible | macOS 10.13+ | External app cannot read game's Metal heap | `VERIFIED — PUBLIC API` | **Medium** | Process `ri_phys_footprint` |
| **Memory bandwidth** | `IOReport` (`AMCC` / `DCS` / `DRAM` channels, `E04`) | Private | System-wide | None (read) | Low | Apple Silicon | Undocumented channel scaling | `EXPERIMENTAL` | **Low** | Report `UNAVAILABLE` |

---

## 4. Gaming Telemetry

| Metric Name | Proposed Data Source | Public / Private | Scope | Required Permissions | Expected Overhead | Supported macOS | Accuracy Limitations | Verification Status | Production Suitability | Recommended Fallback |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Current / Average FPS** | `MTL_HUD_LOGGING_ENABLED=1` (`OSLog`) or Game Benchmark (`E07`) | Public (opt-in) / Game | Process-specific | Launch env var or game benchmark | Low | macOS 13+ | Cannot measure arbitrary uninstrumented games | `GAME INTEGRATION REQUIRED` | **High (when available)** | Report `UNAVAILABLE` |
| **Frame times / 1% Low / 0.1% Low / Percentiles / Pacing / Stutter** | Game `frames.csv` (`E07`) or `metal-HUD:` `OSLog` intervals | Game / Public (opt-in) | Process-specific | Launch env var or game benchmark | Low | macOS 13+ | `OSLog` `metal-HUD:` logs ~1 Hz summary; per-frame needs `frames.csv` | `GAME INTEGRATION REQUIRED` | **High (when available)** | Report `UNAVAILABLE` |
| **Rendering resolution & Graphics settings** | Game config files (e.g., `UserSettings.json`, `E08`) & `summary.json` (`E07b`) | Game-specific | Process-specific | User file read | Negligible | All | Static on-disk config; may lag live menu changes | `GAME INTEGRATION REQUIRED` | **High** | N/A |
| **Active graphics API** | `otool -L` / Mach-O inspection (`E05`) or compatibility layer env | Public (static) | Process-specific | None (read app bundle) | Negligible | All | Static binary linkage (`Metal.framework`) | `VERIFIED — PUBLIC API` | **High** | N/A |
| **Shader compilation activity** | Indirect: CPU spike + `ccs_cache` growth (`E06`) / Instruments | Indirect | Process-specific | None | N/A | All | No public external shader-compile event API | `UNAVAILABLE` | **Unusable** | Report `UNAVAILABLE` |
| **Game process identification** | `NSWorkspace.shared.runningApplications` + `libproc` | Public | System-wide | None | Negligible | All | Matches bundle ID / executable path | `VERIFIED — PUBLIC API` | **High** | N/A |

---

## 5. Power & Thermal Telemetry

| Metric Name | Proposed Data Source | Public / Private | Scope | Required Permissions | Expected Overhead | Supported macOS | Accuracy Limitations | Verification Status | Production Suitability | Recommended Fallback |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **System / CPU / GPU power** | `IOReport` (`Energy Model`, `E04`, `E11`) / `powermetrics` | Private / Privileged | System-wide SoC | `IOReport`: None; `powermetrics`: Root (`E10`) | Low | macOS 11+ | Needs unit calibration; system-wide only | `VERIFIED — PRIVATE INTERFACE` | **High (calibrated)** | `powermetrics` (sudo) |
| **Battery discharge rate** | `IOPSCopyPowerSourcesInfo` / `AppleSmartBattery` `IORegistry` (`E04`) | Public (IOKit) | System-wide | None | Negligible | All MacBooks | Only meaningful on battery; ~1–5s update cadence | `VERIFIED — PUBLIC API` | **High** | `ioreg` |
| **Thermal pressure** | `ProcessInfo.processInfo.thermalState` (`E09`) | Public | System-wide | None | Negligible | macOS 10.10.3+ | Coarse 4-state enum | `VERIFIED — PUBLIC API` | **High** | N/A |
| **Actual sensor temperatures** | `IOHIDEventSystemClient` (`E13`) / `AppleSMC` | Private | SoC diodes | None (read) | Low-Mod | Chip-specific | Undocumented keys shift across M1–M5 | `EXPERIMENTAL` | **Low** | `ProcessInfo.thermalState` |
| **Fan speed (RPM)** | `AppleSMC` (`F0Ac` key) | Private | System-wide | None (read) | Negligible | Active-cooled Macs | Undocumented SMC key; N/A on fanless Air | `DOCUMENTED — NOT LOCALLY VERIFIED` | **Medium** | Report `UNAVAILABLE` |
| **Power efficiency & Energy per frame** | Derived: `Average Watts / Average FPS` (when both verified) | Derived | Session-level | Same as inputs | Negligible | All | Only valid when FPS is genuinely measured | `GAME INTEGRATION REQUIRED` | **High** | Report `UNAVAILABLE` |
