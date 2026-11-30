# 04 — Unified Memory Telemetry Verification

**Experiment ID:** `A-02` & `A-02b` (`audit/evidence/A02_cpu_mem_overhead.txt`, `audit/evidence/A02b_vm_stat_ref.txt`)

## 1. Dynamic Page Size & VM Statistics
- `host_page_size(mach_host_self(), &pageSize)` dynamically verified **`16384` bytes (16 KB)** on Apple M5.
- `host_statistics64(HOST_VM_INFO64)` snapshot (`A02`):
  - `active`: `4822.0 MB`, `inactive`: `4570.0 MB`, `wired`: `2235.3 MB`, `compressed` (`compressor_page_count`): `3409.0 MB`, `free`: `471.2 MB`, `speculative`: `240.9 MB`, `purgeable`: `122.3 MB`.
- **Cross-Check vs `vm_stat` (`A02b`):** `vm_stat` reported `Pages active=308689` (`4823.3 MB`), `inactive=292528` (`4570.7 MB`), `wired=143056` (`2235.3 MB`), `occupied by compressor=218094` (`3407.7 MB`)—matching `A02` within normal live-system drift.

## 2. Double-Counting & Semantic Distinctions
- **Do NOT double-count `purgeable` or `file-backed`:** `active + inactive + wired + compressed + free + speculative = 15,748.4 MB` (~15.4 GB of 16 GB). `purgeable` (`122.3 MB`) is a **subset** of `active`/`inactive`. Adding `purgeable` or `external` (`file-backed`) to `active + inactive` double-counts physical RAM.
- **Available Memory != Free Pages:** `free` (`471.2 MB`) is low by design; `inactive` + `purgeable` + `speculative` (~`4.9 GB`) are reclaimable before compression/swap occurs.
- **Memory Pressure & Swap:** `sysctl kern.memorystatus_vm_pressure_level` returned `1` (Normal) and `vm.swapusage` returned `total = 1024.00M  used = 218.06M  free = 805.94M  (encrypted)`.
- **Per-Process Memory:** Always use `proc_pid_rusage` `ri_phys_footprint` (physical memory footprint, `1.42–1.52 MB` in `A02`) rather than `pti_resident_size` (`5.70–5.80 MB` RSS, which includes shared pages) or `pti_virtual_size` (allocated address space).
