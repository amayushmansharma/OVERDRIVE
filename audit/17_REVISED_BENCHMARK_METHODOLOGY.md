# 17 — Revised Scientific Benchmarking Methodology

## 1. Strict Separation of Experimental Categories
Never combine these 4 outcomes into a single "FPS improvement %" claim:
1. **Category 1 — Equivalent Visual Quality:** Same `UserSettings.json` & resolution; tests OS/background-workload impact.
2. **Category 2 — Equivalent Performance:** Tests power/thermal reduction at matched FPS (e.g., upscaling + cap).
3. **Category 3 — Performance-Quality Trade-off:** Explicitly discloses visual preset reductions alongside FPS gain.
4. **Category 4 — Frame-Rate Limiting:** Explicitly discloses lower FPS cap alongside Watts & thermal-state reduction.

## 2. Controls & Synchronization Fixes
- **Game Mode Confounding (Concern H):** Fullscreen vs. Windowed comparison **cannot** isolate macOS Game Mode alone because WindowServer compositing, display scaling, and VSync/ProMotion behavior also change between windowed and fullscreen modes. Label any such comparison as confounded.
- **Energy-per-Frame Synchronization:** `IOReport` energy sampling **must** be bracketed to the exact start/end timestamps of the benchmark run ($t_{\text{start}}, t_{\text{end}}$ from `summary.json` / `frames.csv`), computing $\text{J/frame} = \frac{E_{\text{SoC}}(t_{\text{end}}) - E_{\text{SoC}}(t_{\text{start}})}{N_{\text{frames}}}$.
- **Minimum Protocol:** AC-plugged (or explicitly battery-isolated), $\ge 5$ min thermal cool-down to `thermalState == .nominal`, 1 discarded shader warm-up run, $N \ge 3$ alternating runs (`A, B, A, B, A, B`), reporting Median + IQR / Mean $\pm$ SD.
