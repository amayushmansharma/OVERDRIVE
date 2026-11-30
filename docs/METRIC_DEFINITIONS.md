# Metric Definitions & Conventions

- **`cpu.utilization.system` (`percent_total_capacity`):** `(user + system + nice) / total_ticks * 100` from `host_statistics64(HOST_CPU_LOAD_INFO)`. First sample is `insufficient_samples` (`value: null`).
- **`cpu.utilization.core.<idx>` (`percent_one_core`):** Per-logical-core utilization from `host_processor_info(PROCESSOR_CPU_LOAD_INFO)` with deterministic `vm_deallocate`. Exposed by logical index only (no fabricated P/E core labels).
- **`self.cpu.utilization_one_core` / `target_process.cpu.utilization_one_core` (`percent_one_core`) & `*_total` (`percent_total_capacity`):** Process `ri_user_time + ri_system_time` (`proc_pid_rusage`) converted from Mach absolute ticks via `mach_timebase_info` (`numer / denom`) to nanoseconds and divided by `CLOCK_UPTIME_RAW` elapsed nanoseconds. External `--pid` sessions emit under `target_process.*` (never `self.*`). Multithreaded processes can exceed `100%` of one core.
- **Unified Memory (`bytes`):** Component VM pages (`free`, `active`, `inactive`, `wired`, `compressed`, `purgeable_subset`, `speculative`) multiplied by dynamic `host_page_size`. `purgeable_subset` is a subset of active/inactive and is never added on top.
- **`memory.pressure.level` (`categorical_state`):** `kern.memorystatus_vm_pressure_level` (`normal`, `warn`, `critical`, or `unknown(N)`).
- **`thermal.state` (`categorical_state`):** `ProcessInfo.processInfo.thermalState` (`nominal`, `fair`, `serious`, `critical`). Never converted to °C.
- **`power.cpu.experimental` / `power.gpu.experimental` (`watts`):** Opt-in only (`--experimental-power`), derived from `IOReport` `Energy Model` (`mJ`/`nJ`) deltas over actual monotonic interval. Marked `experimental` (`reference_cross_validated_at_idle` on `Mac17,2`).
