# 03 — CPU Telemetry Verification

**Experiment ID:** `A-02` (`audit/probes/cpu_mem_overhead_probe.swift` → `audit/evidence/A02_cpu_mem_overhead.txt`)  
**Exit Status:** `0`

## 1. Verified APIs & Measurements
- **System-Wide CPU (`host_statistics64(HOST_CPU_LOAD_INFO)`):** Returns cumulative 32-bit ticks (`user`, `system`, `idle`, `nice`). Over a 500 ms interval: `SYS_CPU_PCT=14.26% (user=8.23% sys=6.02%)`.
- **Per-Core CPU (`host_processor_info(PROCESSOR_CPU_LOAD_INFO)`):** Previously unverified in Phase 1. Verified returning `PER_CORE_COUNT=10` on M5 (`CORE_00=41.67%`, `CORE_01=50.00%`, `CORE_02=22.00%`, `CORE_03=14.00%`, `CORE_04=10.00%`, `CORE_05=6.00%`, `CORE_06..09=0.00%`, mean = `14.37%`, matching `SYS_CPU_PCT`).
  - *Note:* `host_processor_info` returns a `vm_allocate`d buffer; caller **must** call `vm_deallocate` to prevent memory leaks.
- **Per-Process CPU (`libproc` / `proc_pid_rusage`):** `RUSAGE_INFO_V4` (`ri_user_time + ri_system_time` in nanoseconds) and `PROC_PIDTASKINFO` (`pti_total_user + pti_total_system`) work for same-user processes without root.

## 2. Measurement Conventions & Edge Cases
- **Multi-core Process CPU % Convention:** A multi-threaded game using 4 cores can report **up to 400%** on a single-core scale (`100%` = 1 logical CPU) or **40%** on a machine-normalized scale (`100%` = all 10 cores). OVERDRIVE must report **both** or explicitly label `% of 10-core capacity` vs `% of 1 core (Activity Monitor style)`.
- **Counter Rollover:** `host_statistics64` / `host_processor_info` tick counters are unsigned 32-bit (`natural_t`); Swift probes must use wrapping subtraction (`&-`) and guard against `deltaTotal == 0`.
- **PID Reuse & Process Exit:** `proc_pidinfo` returns `0` (`ESRCH`) when a process exits; pairing `pid` with `proc_bsdinfo.pbi_start_tvsec` (`A07`) prevents PID-reuse misattribution.
- **CPU Frequency & Power:** Public Mach/libproc APIs do **not** expose CPU MHz or CPU Watts (see `05_IOREPORT_POWER_VERIFICATION.md`).
