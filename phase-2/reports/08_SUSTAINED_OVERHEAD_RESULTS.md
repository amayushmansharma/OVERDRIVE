# 08 — Sustained Release Overhead Results (Milestone 2.7)

**Measurement Harness:** `scripts/measure_sustained_overhead.py` (relative paths, validates exit codes & sample counts) running `.build/release/overdrive`  
**Raw Evidence:** `phase-2/evidence/overhead/sustained_overhead_report.json`, `raw_default_1hz_120s.jsonl`, `raw_experimental_power_1hz_120s.jsonl`

## 1. Sustained 120-Second Release Measurements (1 Hz)

| Run (`120/120 samples` @ `1000 ms`, `COMPLETE`) | `getrusage` CPU (1 Core %) | Self CPU (1 Core Avg / Steady) | `phys_footprint` First → Last (Peak) | Footprint Delta (Post-Warmup) | RSS Last | Latency Med / P95 / Max | Missed Deadlines |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **`default_1hz_120s`** (Public APIs only) | **`0.1510%`** (`0.1470s` user + `0.0328s` sys) | **`0.1466%`** / `0.1467%` | `1.844 MB` → `3.610 MB` (`3.610 MB`) | `+0.188 MB` | `12.188 MB` | `0.284` / `0.472` / `0.603 ms` | `0` |
| **`experimental_power_1hz_120s`** (`--experimental-power`) | **`0.6504%`** (`0.2447s` user + `0.5303s` sys) | **`0.5638%`** / `0.5662%` | `4.282 MB` → `5.204 MB` (`5.610 MB`) | `-0.297 MB` | `15.047 MB` | `4.692` / `6.395` / `7.763 ms` | `0` |

## 2. Sampling Interval Sweep (Default Public Providers, all `COMPLETE`)

| Interval & Samples | `getrusage` CPU (1 Core %) | Self CPU (1 Core Avg) | Peak `phys_footprint` | Median Latency | Missed Deadlines |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `250 ms` (`40/40`) | `0.8644%` | `0.7211%` | `3.594 MB` | `0.369 ms` | `0` |
| `500 ms` (`20/20`) | `0.4233%` | `0.2971%` | `3.579 MB` | `0.334 ms` | `0` |
| `1000 ms` (`120/120`) | `0.1510%` | `0.1466%` | `3.610 MB` | `0.284 ms` | `0` |
| `2000 ms` (`5/5`) | `0.2093%` *(startup-skewed)* | `0.0913%` | `3.407 MB` | `0.200 ms` | `0` |
| `5000 ms` (`3/3`) | `0.0952%` | `0.0349%` | `3.344 MB` | `0.278 ms` | `0` |

## 3. Benchmark Parse Timing (3,163-Frame Cyberpunk Run)
- **Swift Release (`overdrive bench parse`):** `74.17 ms` wall time (`EXIT=0`).
- **Python Reference (`cyberpunk_bench_parser_v2.py`):** `206.93 ms` wall time (`EXIT=0`).

## 4. Engineering Budget Evaluation
- **Default 1 Hz Engine (`0.1510%` `getrusage` / `0.1466%` self CPU of 1 core, `3.610 MB` peak `phys_footprint`):** **MEETS BOTH TARGETS** (`<0.5%` CPU, `<10 MB` footprint). **No sustained memory growth observed during the measured 120s interval.**
- **Optional `--experimental-power` (`0.6504%` `getrusage` CPU of 1 core, `5.610 MB` peak `phys_footprint`):** **EXCEEDS the `0.5%` CPU target** due to iterating all 169 `IOReport` `Energy Model` channels (`0.5303s` kernel sys time over 119s). Remains **disabled by default** and classified `CONDITIONAL PASS` under Gate P2-H.
