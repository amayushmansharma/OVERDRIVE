# 09 — Final Capability Matrix (Milestone 0)

Classifications: `VERIFIED FOR INITIAL SCOPE` | `REFERENCE-CROSS-VALIDATED AT IDLE` | `EXPERIMENTAL` | `PRIVILEGED OPTIONAL` | `GAME-SPECIFIC` | `DOCUMENTED BUT UNVERIFIED` | `USER APPROVAL REQUIRED` | `UNSUPPORTED` | `EXCLUDED` | `BLOCKED`

| Capability | Phase 1 | Phase 1.5 | Milestone 0 Status | Evidence ID | Source / API | Privileges | Public / Private | Overhead / Notes |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **System CPU utilization** | `VERIFIED — PUBLIC API` | `PRODUCTION READY` | **`VERIFIED FOR INITIAL SCOPE`** | `A02`, `M0_overhead_v2` | `host_statistics64` | None | Public | `0.0002%` 1-core @ 1 Hz (combined Mach) |
| **Per-core CPU utilization** | `DOCUMENTED` | `PRODUCTION READY` | **`VERIFIED FOR INITIAL SCOPE`** | `A02`, `M0_overhead_v2` | `host_processor_info` + `vm_deallocate` | None | Public | Included in `0.0002%` Mach |
| **Per-process CPU utilization** | `VERIFIED — PUBLIC API` | `PRODUCTION READY` | **`VERIFIED FOR INITIAL SCOPE`** | `A02`, `M0_overhead_v2` | `libproc` (`proc_pid_rusage`) | None (user PIDs) | Public | `0.0009%` (`proc_json` @ 1 Hz) |
| **CPU active residency** | `VERIFIED — PRIVATE` | `EXPERIMENTAL` | **`EXPERIMENTAL`** | `A03` | `IOReport` `CPU Stats` (`24Mticks`) | None | Private | Requires `IOReport` provider |
| **CPU frequency (MHz)** | `VERIFIED — PRIVATE` | `UNSUPPORTED` | **`UNSUPPORTED`** | `A03` | `IOReport` voltage states only | None | Private | No MHz without `pmgr` DVFS table |
| **CPU power (W)** | `VERIFIED — PRIVATE` | `EXPERIMENTAL` | **`REFERENCE-CROSS-VALIDATED AT IDLE`** | `A08` | `IOReport` `Energy Model` (`mJ`) | None (`pm`: `sudo`) | Private | `MAE=0.0075W` (post-startup idle); `EXPERIMENTAL` for gaming |
| **GPU active residency** | `VERIFIED — PRIVATE` | `EXPERIMENTAL` | **`EXPERIMENTAL`** | `A03` | `IOReport` `GPU Stats` (`PWRCTRL`) | None | Private | System-wide only |
| **GPU frequency (MHz)** | `VERIFIED — PRIVATE` | `UNSUPPORTED` | **`UNSUPPORTED`** | `A03` | `IOReport` | None | Private | No MHz directly |
| **GPU power (W)** | `VERIFIED — PRIVATE` | `EXPERIMENTAL` | **`REFERENCE-CROSS-VALIDATED AT IDLE`** | `A08` | `IOReport` `GPU Energy` (`nJ`) | None (`pm`: `sudo`) | Private | `0.0001W` vs `0.0000W` idle; `EXPERIMENTAL` for gaming |
| **DRAM power (W)** | `EXPERIMENTAL` | `EXPERIMENTAL` | **`EXPERIMENTAL`** | `A03`, `A08` | `IOReport` `DRAM` (`mJ`) | None | Private | Not reported by `powermetrics --samplers cpu_power,gpu_power` |
| **Unified memory usage** | `VERIFIED — PUBLIC API` | `PRODUCTION READY` | **`VERIFIED FOR INITIAL SCOPE`** | `A02`, `A02b` | `host_statistics64` + `host_page_size` | None | Public | No double-counting `purgeable` |
| **Memory pressure & Swap** | `VERIFIED — PUBLIC API` | `PRODUCTION READY` | **`VERIFIED FOR INITIAL SCOPE`** | `A02b`, `M0_preflight` | `sysctl` | None | Public | Exact |
| **Physical memory footprint** | `VERIFIED — PUBLIC API` | `PRODUCTION READY` | **`VERIFIED FOR INITIAL SCOPE`** | `A02`, `M0_overhead_v2` | `proc_pid_rusage` (`ri_phys_footprint`) | None (user PIDs) | Public | Verified `4.61 MB` @ 1 Hz |
| **Thermal state** | `VERIFIED — PUBLIC API` | `PRODUCTION READY` | **`VERIFIED FOR INITIAL SCOPE`** | `E09`, `M0_preflight` | `ProcessInfo.thermalState` | None | Public | Coarse 4-state (`0`–`3`) |
| **CPU & GPU temperature (°C)** | `EXPERIMENTAL` | `REJECTED` | **`EXCLUDED`** | `A04` | `IOHID` `PMU tdie*` | None | Private | Unidentified dies, `-9201.14°C` sentinels |
| **Fan RPM** | `DOCUMENTED` | `UNSUPPORTED` | **`EXCLUDED`** | `A04` | `AppleSMC` UserClient | None (read) | Private | `0` `ioreg` fan lines |
| **Game detection** | `VERIFIED — PUBLIC API` | `PRODUCTION READY` | **`VERIFIED FOR INITIAL SCOPE`** | `A07`, `A09` | `NSWorkspace` + `libproc` | None | Public | Bundle + path + `(pid, start_tvsec)` |
| **Live Cyberpunk FPS** | `GAME INTEGRATION` | `USER APPROVAL` | **`EXCLUDED`** (M0 `A09` inconclusive) | `A09` | `MTL_HUD_LOGGING_ENABLED` | Launch env | Public (opt-in) | 0 `metal-HUD` lines captured in 25s |
| **Universal live FPS** | `UNAVAILABLE` | `UNSUPPORTED` | **`UNSUPPORTED`** | `A01`, `E05` | Blocked by SIP / Hardened Runtime | N/A | N/A | Never substitute `CGDisplay` / capture |
| **Live individual frame times** | `UNAVAILABLE` | `UNSUPPORTED` | **`UNSUPPORTED`** | `A09` | N/A | N/A | N/A | N/A |
| **Benchmark FPS & frame times** | `GAME INTEGRATION` | `GAME INTEGRATION` | **`GAME-SPECIFIC`** (`VERIFIED` on Cyberpunk) | `M0_bench_repro` | `frames.csv` + `summary.json` | User file read | Game-specific | `3,163` frames, `8/8` tests pass |
| **Benchmark completeness check** | N/A | N/A | **`VERIFIED FOR INITIAL SCOPE`** | `M0_bench_repro`, `M0_bench_tests_v2` | `cyberpunk_bench_parser_v2` | User file read | Game-specific | Strict `0..N-1` + rounding bound |
| **Config discovery** | `GAME INTEGRATION` | `GAME INTEGRATION` | **`GAME-SPECIFIC`** (read-only) | `E08` | `UserSettings.json` | User file read | Game-specific | Read-only metadata |
| **Config modification** | `GAME INTEGRATION` | `GAME INTEGRATION` | **`EXCLUDED`** (deferred to Phase 3+) | `08_CFG` | Atomic writer (design only) | User file write | Game-specific | Out of Phase 2 MVP scope |
| **Monitoring overhead (1 Hz)** | Unmeasured | `PRODUCTION READY` | **`VERIFIED FOR INITIAL SCOPE`** | `M0_overhead_v2` | `proc_pid_rusage` (`rusage_info_v4`) | None | Public | `0.0110%` 1-core, `4.61 MB` footprint |
