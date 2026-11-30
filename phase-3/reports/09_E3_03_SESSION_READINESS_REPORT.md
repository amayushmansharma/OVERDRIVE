# OVERDRIVE Phase 3 — Experiment E3-03 Session Readiness & Background Contention Report

**Date:** `2026-11-30`
**Experiment ID:** `E3-03` (`controlled_memory_cpu_contention`)
**Final Status:** **`COMPLETE` (`2` valid completed trials `r1`, `r2`; `1` preserved safety abort `r3`)** — *No additional E3-03 benchmarks required or requested.*
**Comparison Baseline:** `E3-02` (`baseline_locked_1hz`, `n = 3` verified valid trials)
**Target Host & Locked Config:** `Mac17,2` (Apple M5 10c/10c, 16 GB Unified Memory, macOS `26.7.2` Build `25G332`), Cyberpunk 2077 `2.31`, `1800x1125` Fullscreen, MetalFX `Auto` (`ResolutionScaling=FSR2`), FSR3 Frame Generation enabled (`canonical_settings_sha256 = 05abcb421f36d76d3814e51c572dea40aafa1aed39b1dafa375e17d7faf25004`).

---

## 1. E3-03 Trial Outcomes & Preserved Thermal Safety Abort
All artifacts under `phase-3/experiments/E3-03/trials/` remain untouched with verified SHA-256 hashes (`0` `UserSettings.json` diffs on valid trials):

| Trial | State | Completeness / Safety Reason | Rendered / Presented Avg FPS | 1% Low FPS (Slowest 1%) | P99 FT (ms) | In-Window Thermal |
| :--- | :---: | :--- | :---: | :---: | :---: | :---: |
| **`r1`** | **`COMPLETE`** | `complete_verified` (`3,072` / `6,144` frames, `64.229 s`) | `47.829` / `95.657` | `37.252` | `26.013` | `nominal` (`64 / 64`) |
| **`r2`** | **`COMPLETE`** | `complete_verified` (`3,074` / `6,148` frames, `64.236 s`) | `47.855` / `95.709` | `36.350` | `25.993` | `nominal` (`64 / 64`) |
| **`r3`** | **`ABORTED`** *(preserved)* | **Preflight thermal safety gate:** `thermal_not_nominal:fair` at `2026-11-30T16:26:14Z` | *Not run* | *Not run* | *Not run* | Preflight `fair` |

- `r3` aborted cleanly during preflight immediately after `r2`'s cooldown window due to cumulative thermal heat carryover (`thermal_state = "fair"`). All raw state history and preflight diagnostics in [r3/trial_record.json](file:///Users/ayushmansharma/Downloads/FPS/OVERDRIVE/phase-3/experiments/E3-03/trials/E3-03_controlled_memory_cpu_contention_r3/trial_record.json) are preserved unmodified.

---

## 2. E3-03 (`n = 2`) vs E3-02 (`n = 3`) Performance Comparison
Generated reproducibly by [compare_e3_03_vs_e3_02.py](file:///Users/ayushmansharma/Downloads/FPS/OVERDRIVE/phase-3/scripts/compare_e3_03_vs_e3_02.py) into [e3-03_vs_e3-02_comparison.json](file:///Users/ayushmansharma/Downloads/FPS/OVERDRIVE/phase-3/experiments/E3-03/e3-03_vs_e3-02_comparison.json):

| Metric | `E3-02` Mean (`n = 3`) | `E3-03` Mean (`n = 2`) | Difference (`%`) | `E3-02` Noise Floor (`2 * CV%`) | Exceeds Noise Floor? | Statistical Inference |
| :--- | :---: | :---: | :---: | :---: | :---: | :--- |
| **Rendered Avg FPS** | `47.849` | `47.842` | **`-0.015%`** | `0.445%` | **No** | `underpowered` (`n=2 < 4`) |
| **Presentation Avg FPS** | `95.698` | `95.683` | **`-0.015%`** | `0.445%` | **No** | `underpowered` (`n=2 < 4`) |
| **1% Low FPS (Slowest 1%)** | `36.106` | `36.801` | **`+1.926%`** | `5.625%` | **No** | `underpowered` (`n=2 < 4`) |
| **Median Frame Time (ms)** | `20.680` | `20.667` | **`-0.060%`** | `0.604%` | **No** | `underpowered` (`n=2 < 4`) |
| **P95 Frame Time (ms)** | `24.164` | `24.172` | **`+0.036%`** | `0.537%` | **No** | `underpowered` (`n=2 < 4`) |
| **P99 Frame Time (ms)** | `26.074` | `26.003` | **`-0.271%`** | `1.819%` | **No** | `underpowered` (`n=2 < 4`) |

**Conclusion:** Every observed difference is well inside `E3-02`'s baseline run-to-run variance (`>2x median` spikes: `0–2` frames in `E3-02` vs `0–1` frame in `E3-03`). **No meaningful FPS degradation is apparent** under the tested background session.

---

## 3. Actual Background Resource Consumption Audit (Raw Telemetry)
Inspecting the `64` in-benchmark `1 Hz` telemetry samples per valid run shows **why** no FPS drop occurred — background resource pressure in `E3-03` remained in the same operating regime as `E3-02`:

| Trial | System CPU Med (%) | Target (`Cyberpunk2077`) CPU Med (%) | Derived Background CPU Med / Max (%) | Swap Used Med (GiB) | Compressed VM Med (GiB) | Target Phys Footprint Med (GiB) | Memory Pressure Counts (`normal`/`warn`/`critical`) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `E3-02 r1` | `27.24%` | `18.96%` | `6.91%` / `22.34%` | `3.780` | `3.331` | `8.479` | `0` / `64` / `0` |
| `E3-02 r2` | `26.98%` | `19.58%` | `7.19%` / `12.72%` | `3.747` | `3.127` | `8.482` | `58` / `6` / `0` |
| `E3-02 r3` | `28.08%` | `19.50%` | `7.80%` / `17.57%` | `3.458` | `3.748` | `8.606` | `0` / `64` / `0` |
| **`E3-03 r1`** | `27.37%` | `19.55%` | `6.60%` / `21.21%` | `3.105` | `3.292` | `8.632` | `28` / `36` / `0` |
| **`E3-03 r2`** | `28.52%` | `19.66%` | `7.36%` / `31.97%` | `3.066` | `3.416` | `8.742` | `0` / `64` / `0` |

- Background CPU outside Cyberpunk stayed near `~6.6%–7.4%` median in `E3-03` (comparable to `6.9%–7.8%` in `E3-02`, with one transient peak at `31.97%` in `r2`).
- Unified memory swap (`3.07–3.11 GiB`) and compressed VM (`3.29–3.42 GiB`) were no higher than `E3-02`, and **`memory.pressure.level = critical` was never reached (`0` samples)**.

---

## 4. Limitations & Uncontrolled Variables
1. **Small Sample Size (`n = 2` vs `n = 3`):** Insufficient statistical power (`underpowered: true`, `min(n1, n2) = 2 < 4` for Mann-Whitney U). Results are descriptive plus noise-floor bounded, not definitive null proof.
2. **Non-Randomized Sequential Sessions:** `E3-02` and `E3-03` ran sequentially rather than interleaved A/B order.
3. **Uncontrolled Background Composition:** Exact background applications/tabs were not pinned to synthetic sustained RAM/CPU stress levels; `E3-03` reflects realistic moderate session background load (`~7%` CPU overhead), not extreme critical-memory starvation (`memory.pressure.level == critical`) or heavy sustained background compilation.
4. **Thermal Carryover:** Sequential runs caused `thermal_state = fair` before `r3`, showing thermal state is sensitive across back-to-back runs on a thin 14-inch MacBook Pro even with `120 s` cooldowns.

---

## 5. Product Decision: Session Readiness Feature Architecture
Because modest background apps produced **zero meaningful FPS degradation** and Cyberpunk itself drives most `16 GB` unified memory pressure, **OVERDRIVE's Session Readiness feature MUST be implemented strictly as an evidence-based, read-only advisory check** — **never** as a placebo RAM cleaner (`purge`) or automatic background process killer:
- **Advisory Signals Surfaced Pre-Launch & Live:**
  1. `AC Power / Low Power Mode`: warns clearly when unplugged or when Low Power Mode is enabled.
  2. `Thermal Pressure (thermal.state)`: distinguishes `nominal` (Ready) vs `fair` (Thermal Carryover Advisory — as observed dynamically in `E3-03 r3`) vs `serious`/`critical` (Throttling Risk Warning).
  3. `Memory & Background Contention`: reports live `memory.pressure.level`, `memory.swap.used`, and high sustained non-game CPU (`> 15%–20%` sustained host CPU outside target PID) as neutral diagnostics letting the user decide whether to close heavy apps manually.
- **Explicit Non-Goals:** Zero automated `kill`/`SIGKILL`, zero `sudo purge` placebo memory flushing, zero fabricated FPS-gain percentages.
