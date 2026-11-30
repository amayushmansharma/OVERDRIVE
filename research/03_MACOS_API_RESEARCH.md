# 03 — macOS APIs, System Interfaces & CLI Utilities

## 1. Programmatic Interfaces Evaluation

| Interface | Data Provided | Public & Supported? | Apple Silicon / Target Verified? | Root / Entitlements? | Monitor / Modify Other Procs? | Continuous Monitoring & Stability | Production Suitability |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **`ProcessInfo.thermalState`** | Coarse thermal pressure (0–3) & `isLowPowerModeEnabled` | **Yes** (Foundation) | Yes (`E09`) | None | System-wide only | Negligible overhead; stable | **High — Core** |
| **`MTLCreateSystemDefaultDevice()`** | GPU name, UMA flag, `recommendedMaxWorkingSetSize`, RT/Metal4 support | **Yes** (Metal) | Yes (`E09`) | None | Own process only (`currentAllocatedSize`) | Static capability check; stable | **High — Core** |
| **`CoreGraphics` (`CGDisplayCopyDisplayMode`)** | Display resolution, pixel dimensions, refresh rate | **Yes** (CoreGraphics) | Yes (`E09`) | None | System display only | Negligible overhead; stable | **High — Core** |
| **Mach `host_statistics64`** | System-wide CPU ticks (`HOST_CPU_LOAD_INFO`) & VM pages (`HOST_VM_INFO64`) | **Yes** (Darwin/Mach) | Yes (`E09`) | None | System-wide only | Very low overhead (<0.1% CPU); stable | **High — Core** |
| **`sysctl` / `sysctlbyname`** | Hardware model, core counts, swap usage, `kern.memorystatus_vm_pressure_level` | **Yes** (BSD/Darwin) | Yes (`E01`, `E10`) | None (read) | System-wide only | Very low overhead; stable | **High — Core** |
| **`libproc` (`proc_pidinfo`)** | Per-process CPU time, resident/virtual memory, threads | **Yes** (Darwin) | Yes (`E09`) | None for own/same-user PIDs; `EPERM` for root PIDs (`E09`) | **Read-only** for user-owned PIDs | Low overhead if polled at ≥1 Hz | **High — Core** |
| **`NSWorkspace` / `NSRunningApplication`** | Active/frontmost app, bundle ID, PID, graceful terminate | **Yes** (AppKit) | Yes | None | Can launch/terminate user apps | Event-driven; stable | **High — Core** |
| **`OSLog` (`OSLogStore` / `log stream`)** | Unified system logs, including `metal-HUD:` lines if enabled | **Yes** (OSLog) | Yes (doc) | None for own/streamed logs | Reads `metal-HUD:` from Metal apps | Low-moderate overhead | **High — FPS Log Ingestion** |
| **`libIOReport.dylib`** | `Energy Model` (CPU/GPU/ANE/DRAM energy), `CPU Stats`, `GPU Stats` (P-state residency) | **Private / Undocumented** | Yes, works non-root (`E11`) | **None** (`E11`) | System-wide SoC domains | Low overhead; **can break across macOS/SoC gens** | **Medium — Optional/Guarded** |
| **`IOHIDEventSystemClient`** | SoC thermal diode temperatures | **Private / Undocumented** | Symbols/143 svcs found (`E13`) | None (some sensors) | System-wide sensors | Low-mod overhead; **keys shift per chip** | **Low — Experimental Fallback** |
| **`AppleSMC` (IOKit UserClient)** | Fan RPM, SMC temperature/power keys | **Private / Undocumented** | Yes (via `btop`/`Stats`) | Read: none; Write (fan): **Root** | System-wide | Keys change per Mac model | **Low — Avoid Fan Writes** |
| **Metal Performance Counters (`MTLCounterSet`)** | Hardware GPU stage counters | **Yes** (Metal) | Only `timestamp` exposed (`E09`) | Entitlements / Instruments for full sets | **Own process only** | Not usable on third-party games | **Unavailable for external monitoring** |
| **`MetricKit`** | 24-hour aggregated app diagnostics | **Yes** | Yes | None | **Own app only** | Not real-time | **Not applicable** |
| **Darwin `task_for_pid` / Mach task port** | Arbitrary process memory/thread inspection | **Restricted** | Restricted by SIP | Special Apple entitlement + root | Blocked on Hardened Runtime / SIP | N/A | **Unavailable** |

---

## 2. macOS Command-Line Utilities Evaluation

Repeatedly spawning CLI subprocesses (`top`, `ps`, `vm_stat`, `ioreg`) in a tight loop creates unnecessary `fork`/`exec` overhead (~1–5% CPU spikes and Mach port churn). **OVERDRIVE must use native C/Swift APIs (`host_statistics64`, `libproc`, `sysctl`, `IOReport`) in production** rather than shelling out to CLI tools.

| Utility | Purpose & Output | Required Privileges | Overhead & Machine-Readable Output | Limitations & Native Alternative |
| :--- | :--- | :--- | :--- | :--- |
| **`powermetrics`** | Authoritative CPU/GPU/ANE power, frequency, residency, thermal pressure | **Root (`sudo`) strictly required** (`E10`) | Moderate-high overhead; supports `--format plist` | Cannot run sudoless. **Alternative:** `libIOReport.dylib` + `ProcessInfo.thermalState`. |
| **`top` / `ps`** | Process CPU%, memory, state | None (user procs) | High if spawned repeatedly; text parsing | **Alternative:** `libproc` (`proc_listallpids` + `proc_pidinfo`). |
| **`vm_stat`** | Mach VM page statistics (16 KB pages on M5, `E10`) | None | Low; text output | **Alternative:** `host_statistics64(HOST_VM_INFO64)`. |
| **`memory_pressure`** | System memory pressure level & free page percentage | None | `-Q` can block/hang (`E03` task-14); text | **Alternative:** `sysctl kern.memorystatus_vm_pressure_level` + `DispatchSource.makeMemoryPressureSource`. |
| **`sysctl`** | Kernel/hardware parameters (`hw.*`, `vm.swapusage`) | None (read) | Negligible; text | **Alternative:** `sysctlbyname()` C API directly in Swift. |
| **`ioreg`** | Dump IOKit device tree (`AGXAccelerator`, `AppleSMC`, `AppleSmartBattery`) | None | High if dumping full tree (`636 KB+`, `E04`) | **Alternative:** `IOServiceGetMatchingService` + `IORegistryEntryCreateCFProperties`. |
| **`pmset`** | Power settings (`pmset -g`), thermal log (`pmset -g thermlog` streams continuously, `E10`) | Read: none; Write: **Root** | `thermlog` is a blocking stream | **Alternative:** `ProcessInfo` + `IOPSCopyPowerSourcesInfo`. |
| **`taskpolicy`** | Launch or modify process QoS/background clamping (`-b`, `-B`, `-t`, `-l`, `E12`) | User procs: none for `-b`; others: Root | Negligible (one-shot at launch) | Useful one-shot CLI or `setpriority()`/`posix_spawnattr_set_qos_class_np()`. |
| **`nice` / `renice`** | Adjust process scheduling priority (`-20` to `+20`) | Lowering (`>0`): none; Raising (`<0`): **Root** | Negligible | Limited impact on Apple Silicon vs QoS; `setpriority()` C API. |
| **`xctrace` / `sample` / `spindump`** | Profiling, stack sampling, hang diagnostics | `xctrace` requires full Xcode (`E12`); `spindump` requires **Root** | Very high overhead | Developer debugging only, never production telemetry. |
| **`fs_usage` / `iostat`** | Filesystem syscalls (`fs_usage` = **Root**), disk I/O stats | `fs_usage`: **Root**; `iostat`: None | `fs_usage` = very high | Not needed for Phase 2 telemetry. |
| **`launchctl`** | Manage LaunchAgents/Daemons and `setenv` (e.g., `MTL_HUD_ENABLED`) | User domain: none; System: **Root** | Negligible | Useful for LaunchAgents or session env vars. |
