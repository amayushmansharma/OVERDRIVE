# 05 — IOReport Power & Residency Deep Verification

**Experiment ID:** `A-03` (`audit/probes/ioreport_deep_probe.py` → `audit/evidence/A03_ioreport_channels.txt`, SHA-256: `91314b1b54adc3ebf86125da1be044d33be3d68b9edaf9c1f29e1587780e85d9`)  
**Exit Status:** `0` | **Privileges:** None (non-root)

## 1. Discovery, Subscription & Delta Semantics
Using `/usr/lib/libIOReport.dylib`:
1. `IOReportCopyChannelsInGroup` enumerates channels for `"Energy Model"` (`169` channels), `"CPU Stats"` (`72` channels), and `"GPU Stats"`.
2. `IOReportCreateSubscription` creates a persistent subscription handle.
3. `IOReportCreateSamples` at $t_0$ and $t_1$, passed to `IOReportCreateSamplesDelta(s1, s2, NULL)`, yields per-interval deltas.
4. `IOReportChannelGetUnitLabel` returns explicit unit strings (`mJ`, `uJ`, `nJ`, `24Mticks`, `us`).

## 2. Verified Channels on Apple M5 (`T8142`)

| Group | Channel | Subgroup | Reported Unit | Counter Type | 1.01s Idle Sample | Derived Power / Interpretation |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `Energy Model` | `CPU Energy` | — | `mJ` | Simple Integer | `348 mJ` | `0.345 W` (`ECPU 262 + PCPU 87 = 349 mJ`) |
| `Energy Model` | `ECPU` / `PCPU` | — | `mJ` | Simple Integer | `262 mJ` / `87 mJ` | `0.259 W` / `0.086 W` |
| `Energy Model` | `GPU` | — | `mJ` | Simple Integer | `651 mJ` | `0.645 W` |
| `Energy Model` | `GPU Energy` | — | `nJ` | Simple Integer | `652767125 nJ` | `0.646 W` (matches `GPU` `651 mJ`!) |
| `Energy Model` | `DRAM` / `DISP` / `ANE` | — | `mJ` | Simple Integer | `538` / `124` / `0 mJ` | `0.533 W` / `0.123 W` / `0.000 W` |
| `CPU Stats` | `ECPU0..5`, `PCPU0..3` | `CPU Core Performance States` | `24Mticks` | State Residency | `IDLE` + `V0P7..V7P0` / `V0P18..` | Active residency % computable; **MHz requires undocumented DVFS table** |
| `GPU Stats` | `PWRCTRL` | `GPU Power Controller States` | `24Mticks` | State Residency | `IDLE_OFF=3258054`, `PERF=20825642` | System-wide GPU controller residency |
| `GPU Stats` | Histogram channels | `UMA Metric...`, `Spill Buffer...` | `""` / `KiB` | Histogram | `-9223372036854775808` (`INT64_MIN`) | **Trap:** Reading non-simple channels via `SimpleGetIntegerValue` returns `INT64_MIN`! |

## 3. Seven-Stage Verification Verdict

| Metric | Interface Accessible | Counter Readable | Unit Identified | Conversion Verified | Measurement Plausible | Independently Cross-Checked | Production Suitable |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **CPU Power (W)** | Yes | Yes | Yes (`mJ`) | Formula `mJ / (dt_s * 1000)` | Yes (`0.345 W` idle) | **NO** (`sudo powermetrics` pending) | **EXPERIMENTAL** (until calibrated) |
| **GPU Power (W)** | Yes | Yes | Yes (`mJ`/`nJ`) | Formula `nJ / (dt_s * 1e9)` | Yes (`0.646 W` idle) | **NO** (`sudo powermetrics` pending) | **EXPERIMENTAL** (until calibrated) |
| **CPU Active Residency (%)** | Yes | Yes | Yes (`24Mticks`) | `active / (active + idle)` | Yes | **NO** | **EXPERIMENTAL** |
| **CPU / GPU Frequency (MHz)** | Partial (state names `V0P7`) | Yes | No MHz unit | **NO** (needs `pmgr` DVFS table) | N/A | **NO** | **UNSUPPORTED (without DVFS table)** |
