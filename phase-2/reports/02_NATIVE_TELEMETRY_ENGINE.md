# 02 — Native Hardware Telemetry Engine (Milestone 2.2)

**Status:** **Verified**  
**Raw Evidence:** `phase-2/evidence/telemetry/telemetry_default_sample.jsonl`

## 1. Implemented Public Interfaces
- **System & Per-Core CPU (`CPUTelemetry.swift`):** `host_statistics64(HOST_CPU_LOAD_INFO)` (`percent_total_capacity`) and `host_processor_info(PROCESSOR_CPU_LOAD_INFO)` (`percent_one_core` by logical core index, deterministic `vm_deallocate`). First sample explicitly emits `insufficient_samples` (`value: null`).
- **Per-Process Accounting (`ProcessTelemetry.swift`):** `proc_pid_rusage(RUSAGE_INFO_V4)` (`ri_user_time + ri_system_time` in ns) + `proc_pidinfo(PROC_PIDTBSDINFO)` (`pbi_start_tvsec`). Allows `>100%` of one core; resets baseline on PID reuse.
- **Unified Memory (`MemoryTelemetry.swift`):** Dynamic `host_page_size` (`16384` B on M5) + `HOST_VM_INFO64` non-overlapping components (`purgeable_subset` kept distinct), `sysctl vm.swapusage`, `kern.memorystatus_vm_pressure_level`.
- **Thermal (`ThermalTelemetry.swift`):** `ProcessInfo.thermalState` + `isLowPowerModeEnabled` (`@unknown default` handled).
- **Sampling Coordinator (`SamplingCoordinator.swift`):** Actor using `CLOCK_UPTIME_RAW`, 250–60,000 ms range (1000 ms default), deadline-miss detection, failure isolation.

## 2. Verification
- `OverdriveTelemetryTests` (`6/6` tests, including live host 2-sample integration) pass.
- `telemetry_default_sample.jsonl` verified non-zero live system CPU, VM components, `thermal.state = "nominal"`, and zero root privileges.
