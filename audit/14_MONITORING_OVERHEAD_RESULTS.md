# 14 — Monitoring Overhead Verification Results

**Experiment ID:** `A-02` (`audit/probes/cpu_mem_overhead_probe.swift` → `audit/evidence/A02_cpu_mem_overhead.txt`, SHA-256: `71f1ae90ccb86bd7c6aa41dda0a447640664caae5e92789ebc7da2b40c473414`)  
**Scope:** Measured self-CPU (`proc_pid_rusage` `ri_user_time + ri_system_time` over wall time), `ri_phys_footprint`, RSS, and per-sample latency of a compiled `-O` Swift binary polling `host_statistics64(HOST_CPU_LOAD_INFO)`, `host_processor_info(PROCESSOR_CPU_LOAD_INFO)`, `host_statistics64(HOST_VM_INFO64)`, and `proc_pidinfo`.

| Sampling Interval | Samples (2s burst) | Self CPU % | `phys_footprint` | RSS | Avg Sample Latency |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **250 ms** | 8 | `0.0011%` | `1.42 MB` | `5.70 MB` | `96.9 µs` |
| **500 ms** | 4 | `0.0005%` | `1.52 MB` | `5.80 MB` | `90.8 µs` |
| **1000 ms (1 Hz)** | 2 | `0.0003%` | `1.52 MB` | `5.80 MB` | `89.5 µs` |

- **Note on `IOReport` & `OSLog`:** `A-02` measured Mach/`libproc` overhead only; `IOReportCreateSamplesDelta` + JSON serialization will add modest overhead that must be re-measured in Phase 2 Milestone 2.
- **Recommended Default Sampling Interval:** **1000 ms (1 Hz)** for background telemetry (negligible `<0.01%` Mach overhead, aligns with 1 Hz `metal-HUD:` `OSLog` cadence).
