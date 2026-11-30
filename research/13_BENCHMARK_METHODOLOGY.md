# 13 — Scientific Benchmarking Methodology

To prevent placebo claims, every OVERDRIVE benchmark comparison must follow this protocol:

## 1. Controlled Test Conditions
- **Power Source:** Explicitly record AC-plugged vs. battery. Never mix AC and battery runs in one comparison.
- **Display & OS State:** Fixed display resolution and refresh rate; Low Power Mode **off** (unless specifically testing Low Power Mode); Night Shift/True Tone irrelevant to GPU compute, but keep brightness constant for battery tests.
- **Thermal Stabilization:** Before Run 1, idle the Mac until `ProcessInfo.thermalState == .nominal` and fan/chassis reach steady ambient temperature. Maintain a **5-minute cool-down** between runs (or until `thermalState` returns to `.nominal` and baseline idle Watts match).
- **Shader Cache Warm-Up:** Perform 1 discarded warm-up pass after any driver/game update or resolution/preset change so cold shader compilation does not contaminate steady-state results.
- **Background Workload Control:** Log active non-game processes (`>1%` CPU or `>500 MB` RAM) before and during the run. Close non-essential browsers/IDEs for clean baselines.
- **Repeated & Alternating Runs:** Minimum **$N = 3$ runs per configuration** (ideally $N = 5$), executed in **alternating order** (`A, B, A, B, A, B`) to neutralize slow ambient thermal drift.

## 2. Outcome Classification (Never Conflate)
Every benchmark report must explicitly tag which of the 4 distinct outcomes occurred:
1. **Higher Performance at Equivalent Visual Quality** (e.g., background app cleanup reduces 1% low stutter at identical `UserSettings.json`).
2. **Equivalent Performance at Lower Power** (e.g., `MetalFX Quality` + 45 FPS cap vs uncapped native).
3. **Higher Performance via Reduced Visual Quality** (e.g., dropping `VolumetricFog` High → Medium).
4. **Lower Heat/Noise via Frame-Rate Capping** (trading peak FPS for lower Watts and quieter fans).

## 3. Required Metrics & Statistical Reporting
From `frames.csv` + synchronized `IOReport` telemetry:
- **Frame Rate:** Average FPS, Median FPS, **1% Low FPS** (from 99th-percentile frame time), **0.1% Low FPS** (from 99.9th-percentile frame time), Frame-Time StdDev / IQR, and Stutter Count (frames $> 2\times$ median frame time).
- **Power & Efficiency:** Average SoC/CPU/GPU Power (W), Peak Power (W), **Performance-per-Watt** ($\text{Avg FPS} / \text{Avg SoC W}$), **Energy-per-Frame** ($\text{Avg SoC W} / \text{Avg FPS}$ in $\text{J/frame}$ or $\text{mJ/frame}$).
- **Thermals & Memory:** `thermalState` distribution (`%` time in nominal/fair/serious/critical), Peak `phys_footprint` (MB), Swap delta (MB), Compressor delta (MB).
- **Uncertainty:** Report Mean $\pm$ Standard Deviation (or Median + IQR) across the $N$ runs, and measure/subtract OVERDRIVE's own idle sampling overhead ($<0.5\%$ CPU).
