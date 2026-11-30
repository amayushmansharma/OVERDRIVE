# 06 — Monitoring Overhead Reverification

**Probe:** `milestone-0/probes/overhead_probe_v2.swift`  
**Raw Evidence:** `milestone-0/evidence/overhead/M0_overhead_v2.txt`, `M0_resource_h_units.txt`

## 1. CPU Time Unit Audit (`<sys/resource.h>`)
- `ri_user_time` and `ri_system_time` in `rusage_info_v4` are **Mach absolute time / nanoseconds** (`uint64_t` nanoseconds on Apple Silicon macOS); dividing `(u1 - u0)` by monotonic `DispatchTime` wall nanoseconds yields exact dimensionless CPU fraction. Phase 1.5's formula was unit-correct.

## 2. Separated Component & Multi-Interval Measurements

| Stage / Interval | CPU (1 Core %) | CPU (10-Core Total %) | `phys_footprint` (MB) | RSS (MB) | Median Latency | P95 Latency |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `baseline_idle` (1 Hz, 5s) | `0.0001%` | `0.0000%` | `3.84` | `11.25` | `0.8 µs` | `3.5 µs` |
| `mach_cpu_vm` (1 Hz, 10s) | `0.0002%` | `0.0000%` | `3.91` | `11.44` | `50.5 µs` | `119.4 µs` |
| `proc_json` (1 Hz, 10s) | `0.0009%` | `0.0001%` | `4.36` | `12.38` | `362.3 µs` | `2048.6 µs` |
| `ioreport_delta` (1 Hz, 10s) | `0.0106%` | `0.0011%` | `4.42` | `12.44` | `4432.9 µs` | `5218.2 µs` |
| `combined_250ms` (5s) | `0.0444%` | `0.0044%` | `4.55` | `12.56` | `5022.2 µs` | `5846.9 µs` |
| `combined_500ms` (5s) | `0.0226%` | `0.0023%` | `4.59` | `12.61` | `5139.5 µs` | `6054.8 µs` |
| **`combined_1000ms` (1 Hz, 5s)** | **`0.0110%`** | **`0.0011%`** | **`4.61`** | **`12.62`** | **`4785.6 µs`** | **`5607.1 µs`** |
| `combined_2000ms` (5s) | `0.0046%` | `0.0005%` | `4.63` | `12.64` | `4075.4 µs` | `4075.4 µs` |
| `combined_5000ms` (10s) | `0.0020%` | `0.0002%` | `4.63` | `12.64` | `5084.5 µs` | `5084.5 µs` |

## 3. Memory Ownership & Engineering Budget Verdict
- **No Leaks Observed:** `vm_deallocate` on `host_processor_info` and explicit `CFRelease` on `IOReport` samples kept `phys_footprint` flat at `4.55–4.63 MB` across all stages.
- **Budget Verdict:** Phase 2 budgets (`1 Hz` default, `<0.5%` of 1 core, `<10 MB` `phys_footprint`) are **realistic and verified with >40× CPU headroom** (`0.0110%` measured vs `0.5%` budget).
