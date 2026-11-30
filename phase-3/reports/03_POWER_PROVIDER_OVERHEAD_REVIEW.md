# OVERDRIVE Phase 3 — Power Provider Filtering & Sustained Overhead Review (`OD-P3-05`, `OD-P3-06`)

## Changes Made
1. **Two-Pass Pre-Subscription Filtering (`NativeBridge.c`):**
   - Pass 1 scans `IOReportCopyChannelsInGroup(CFSTR("Energy Model"), ...)` scalar channels to check presence of `CPU Energy` and canonical `GPU Energy`.
   - Pass 2 copies only `CPU Energy` + `GPU Energy` (or fallback `GPU` when `GPU Energy` is absent) into a compact `CFMutableDictionary` passed to `IOReportCreateSubscription`. All `167` extraneous sub-rail channels (`ECPU`, `PCPU`, per-cluster, DRAM/ANE/ISP/etc.) are excluded before kernel subscription creation.
   - Records `subscribed_channel_count` (`2`) and `channel_signature` (`CPU Energy(mJ),GPU Energy(nJ)`).
2. **Swift Provider Hardening (`IOReportPowerProvider.swift`, `PowerProviderProtocol.swift`):**
   - Exposes `IOReportSubscriptionInfo(providerVersion: "2.0.0-filtered", subscribedChannelCount, channelSignature)`.
   - Validates expected signature via `IOReportEnergyMath.isExpectedChannelSignature(_:)`.
   - Restricts `ValidationStatus.referenceCrossValidatedAtIdle` strictly to `Mac17,2` + `macOS 26.7.2` + `osBuild == "25G332"` + verified filtered channel signature. Active gaming loads remain explicitly documented as uncalibrated pending `E3-01`.

## Sustained Overhead Comparison (120-Second Idle Benchmarks on Release Binary)
Artifact: `phase-3/evidence/overhead/filtered_ioreport_overhead_report.json`

| Configuration | Duration (s) | Samples | Child `rusage` CPU (1 core) | Steady Self CPU (1 core) | Footprint Last / Delta After Warmup | Latency Median / Max | Missed Deadlines |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| Default 1 Hz (`telemetry --interval-ms 1000`) | 119.57 | 120 / 120 | **0.1460%** | 0.1371% | 3.532 MB / +0.188 MB | 0.296 ms / 1.696 ms | 0 |
| Phase 2 Unfiltered 169-ch `--experimental-power` 1 Hz | ~120 | 120 / 120 | **0.6504%** | — | — | — | — |
| **Phase 3 Filtered 2-ch `--experimental-power` 1 Hz** | 119.17 | 120 / 120 | **0.4768%** | **0.3983%** | **5.563 MB / +0.125 MB** | 2.904 ms / 4.768 ms | **0** |
| Phase 3 Filtered `--experimental-power` 500 ms (2 Hz) | 9.64 | 20 / 20 | 1.8720% | 0.8054% | 5.516 MB / +0.047 MB | 2.917 ms / 4.085 ms | 0 |
| Phase 3 Filtered `--experimental-power` 250 ms (4 Hz) | 9.88 | 40 / 40 | 2.5360% | 1.5264% | 5.563 MB / +0.062 MB | 2.921 ms / 3.882 ms | 0 |

## Engineering Conclusions
- **Target Met (`<0.5%` of 1 core at 1 Hz):** Filtered 2-channel `IOReport` achieves `0.4768%` process-lifetime CPU (`0.3983%` steady-state) — a **26.7% CPU reduction** relative to Phase 2 unfiltered polling (`0.6504%`), corresponding to ~`0.04%–0.05%` of total 10-core host CPU capacity, with `0.125 MB` steady footprint delta (no memory leaks) and `0` missed deadlines.
- **Sampling Cadence Policy:** Because high-frequency polling at `250 ms` raises `IOReport` process CPU to `2.536%` of 1 core, Phase 3 experiments will standardize active telemetry on **1000 ms (1 Hz)** unless an isolated high-resolution sub-study requires otherwise.
- **Still Required:** Idle cross-validation does not establish active gaming calibration. Experiment `E3-01` must measure filtered `IOReport` against `sudo powermetrics` under live 3D rendering before energy-per-frame (`J/frame`) claims are permitted.
