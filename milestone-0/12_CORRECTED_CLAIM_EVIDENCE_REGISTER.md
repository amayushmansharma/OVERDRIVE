# 12 — Corrected Claim & Evidence Register (Milestone 0)

| Claim ID | Claim Summary | Milestone 0 Status | Evidence & Notes |
| :--- | :--- | :--- | :--- |
| **C-01..C-03, C-05..C-07, C-11..C-12, C-14** | Hardware baseline, Metal 4, `powermetrics` sudo, `thermalState`, `libproc`, SIP FPS block, OSS status, `xctrace` Xcode req, Mach/overhead | **VERIFIED** | Preserved from Phase 1.5; `M0_overhead_v2` further measured `0.0110%` 1-core CPU & `4.61 MB` footprint @ 1 Hz with `IOReport`. |
| **C-04** | `IOReport` `Energy Model` CPU/GPU power accuracy | **`REFERENCE-CROSS-VALIDATED AT IDLE`** (Gaming: `EXPERIMENTAL`) | `A-08`: post-startup aligned idle CPU `MAE = 0.0075 W` (`4.69%`), GPU `MAE = 0.0001 W` (`0 mW` floor). Interval 0 startup spike (`3.725 W`) & active-load validation remain limitations. |
| **C-08** | Cyberpunk 2077 `MTL_HUD_LOGGING_ENABLED=1` `OSLog` live FPS | **`INCONCLUSIVE` (Excluded from MVP)** | `A-09`: 0 `metal-HUD` lines captured during 25s Mac App Store launch; env vars cleanly restored (`A09_env_restoration.txt`). |
| **C-09** | Cyberpunk `frames.csv` + `summary.json` complete reproduction | **VERIFIED (Remediated)** | `cyberpunk_bench_parser_v2.py` enforces `0..N-1`, strict JSON/CSV, cumulative rounding tolerance (`0.0208s`), and passes 8/8 expanded test groups. |
| **C-10 / C-13** | `IOHID` °C sensors / Low Power Mode "30–50%" | **EXCLUDED / REJECTED** | Unchanged from Phase 1.5; permanently excluded from MVP. |
| **C-15 (New)** | `macmon` (`25e08b03`) `Energy Model` macOS 27+ spike warning | **VERIFIED (Source)** | `src/metrics.rs` L34–67 confirms `Energy Model` can freeze & spike; `IOReport` must remain isolated & optional. |
