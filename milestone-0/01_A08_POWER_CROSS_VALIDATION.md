# 01 — Experiment A-08: IOReport vs. powermetrics Cross-Validation

**Experiment ID:** `A-08` (`milestone-0/probes/run_a08_sync.sh`)  
**Window (UTC):** `2026-11-30T12:33:10Z` → `2026-11-30T12:33:15Z`  
**Raw Evidence:** `milestone-0/evidence/A08/A08_ioreport_raw.json`, `A08_powermetrics_raw.txt`, `A08_sync_meta.txt`, `A08_crossval_stats.txt`  
**Privileges:** `sudo -v` authenticated *prior* to measurement window (`powermetrics` only; `ioreport_v2.py` ran unprivileged).

---

## 1. Domain & Unit Verification
- **Units:** `ioreport_v2.py` dynamically read `IOReportChannelGetUnitLabel`: `CPU Energy` (`mJ`), `ECPU`/`PCPU` (`mJ`), `GPU` (`mJ`), `GPU Energy` (`nJ`), `DRAM` (`mJ`), `ANE` (`mJ`), `DISP` (`mJ`). All non-simple/histogram channels (`stateCount > 0`, `INT64_MIN`) were excluded (`rejected: []`).
- **Internal Consistency:** In every interval, `ECPU + PCPU` matched `CPU Energy` within `1 mJ` (e.g., Interval 3: `132 + 149 = 281 mJ` == `281 mJ`), and `GPU` (`mJ`) agreed with `GPU Energy` (`nJ` → `mJ`: `474438 nJ = 0.474 mJ` vs `1 mJ` integer-rounded).
- **Domain Matching:** `powermetrics` `CPU Power (mW)` maps to `IOReport` `Energy Model / CPU Energy`; `powermetrics` `GPU Power (mW)` maps to `IOReport` `Energy Model / GPU Energy`. `DRAM` and `DISP` are separate domains not summed into `Combined Power (CPU + GPU + ANE)`.

## 2. Synchronized Comparison Results (`A08_crossval_stats.txt`)

| Metric / Subset | IOReport Mean (W) | powermetrics Mean (W) | MAE (W) | RMSE (W) | MaxDev (W) | Signed Bias (W) | Rel. Error of Mean |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **CPU Power (All 5 intervals)** | `0.8497` | `0.1260` | `0.7349` | `1.6298` | `3.6442` | `+0.7237` | `574.35%` |
| **CPU Power (Intervals 1–4, post-startup)** | `0.1308` | `0.1373` | **`0.0075`** | **`0.0106`** | **`0.0201`** | `-0.0064` | **`4.69%`** |
| **GPU Power (All 5 intervals)** | `0.0001` | `0.0000` | **`0.0001`** | `0.0002` | `0.0005` | `+0.0001` | N/A (`<0.05 W` floor) |

- **Interval 0 Startup Alignment Explanation:** `ioreport_v2.py` began sampling at `18:03:10.13` while `sudo powermetrics` was spawning/initializing, capturing a `3.657 W` `PCPU` process-launch spike in Interval 0 before `powermetrics` began its first `1006.50 ms` window. Across the 4 aligned steady-state intervals (`1..4`), `MAE = 0.0075 W` (`4.69%`), well within the provisional `max(0.1 W, 10%)` criterion.

## 3. Required A-08 Verdicts & Limitations
- **CPU Power:** **`REFERENCE-CROSS-VALIDATED AT IDLE`** (Private API, `EXPERIMENTAL` under gaming loads).
- **GPU Power:** **`REFERENCE-CROSS-VALIDATED AT IDLE`** (Private API; note GPU was at `0 mW` idle floor—active `10–30 W` gaming loads remain unverified).
- **Limitations:** Both tools likely read underlying `AppleCLPC`/`Energy Model` counters (not independent physical wattmeters), and `macmon` (`25e08b03`) documents counter-freeze spikes on newer macOS releases.
