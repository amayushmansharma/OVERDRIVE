# 20 — Phase 2 Engineering Contract (Headless CLI MVP)

1. **Implementation Language:** **Swift 6** (SwiftPM) + thin C bridging target (`libproc`, `mach/host_info.h`, `dlopen(libIOReport)`). Zero third-party dependencies in MVP.
2. **Minimum Viable Telemetry Collector (`overdrive telemetry`):**
   - **Supported Metrics:** System CPU %, Per-core CPU %, User-PID CPU % (explicitly labeled 100%-per-core & 100%-total) & `ri_phys_footprint`, VM memory (`active`, `inactive`, `wired`, `compressed`, `free`, `speculative` — dynamic `host_page_size`, no double-counting), `kern.memorystatus_vm_pressure_level`, `vm.swapusage`, `ProcessInfo.thermalState`, `isLowPowerModeEnabled`.
   - **Gated Metrics (`EXPERIMENTAL` until Milestone 0 `powermetrics` check passes):** `IOReport` `Energy Model` CPU/GPU/DRAM Watts.
   - **Explicitly Unsupported / Excluded Metrics:** CPU °C, GPU °C, Fan RPM, CPU/GPU MHz, Per-process GPU %, Universal live FPS. Must emit `null` / `"UNAVAILABLE"`, never `0` or estimates.
3. **Game Detection:** `NSWorkspace` + `libproc` (`bundleIdentifier` + `proc_pidpath` + `(pid, pbi_start_tvsec)`).
4. **Benchmark Parser (`overdrive bench parse`):** Exact port of `cyberpunk_bench_parser.py` logic (`N / total_s` Avg FPS, Median/P95/P99/P99.9 FT, explicitly labeled Reciprocal P99 & Slowest-1%-Mean 1% Lows, strict NaN/Inf/negative/order rejection).
5. **Sampling & Overhead Targets:** Default `1000 ms` (1 Hz), `<0.5%` CPU, `<10 MB` `phys_footprint`, `vm_deallocate` after every `host_processor_info` call.
6. **Security & Testing:** Runs with SIP/Gatekeeper enabled, zero code injection, zero config writes in MVP unless explicit `profile apply` with `.overdrive.orig.bak` + SHA-256 + game-closed guard. Must pass Swift Testing / XCTest unit suite equivalent to `A06`.
7. **Headless Only:** No SwiftUI/GUI until CLI passes all acceptance gates.
