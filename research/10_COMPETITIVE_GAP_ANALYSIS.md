# 10 — Competitive Gap Analysis

## 1. What Already Exists on macOS?
- **Hardware Monitors (`macmon`, `Stats`, `asitop`, `btop`):** Excellent at displaying real-time CPU/GPU Watts, frequencies, and memory usage. **None** understand games, game configs, Metal HUD logs, or frame-time percentiles.
- **Compatibility Wrappers (`CrossOver`, `Sikarugir`, `Whisky` forks):** Good at running Windows games via Wine/D3DMetal/DXVK. **None** correlate SoC power/thermal pressure with frame times or manage native macOS game configs.
- **Built-in Apple Tools (`Game Mode`, `Metal Performance HUD`, `Instruments`):** Game Mode handles OS scheduling automatically; Metal HUD shows visual FPS/GPU time; Instruments is a heavy developer profiler. **None** provide an automated, user-friendly Performance-per-Watt benchmarking or config-rollback workflow.

## 2. Is OVERDRIVE Differentiated?
- **If positioned as "another system monitor" or "Mac Game Booster": NO.** `macmon` and `Stats` already dominate monitoring, and "RAM boosters" are snake oil.
- **If positioned as a Reproducible Gaming Telemetry, Config & Performance-per-Watt Engine: YES.** No open-source macOS tool currently unifies:
  1. Sudoless Apple Silicon telemetry (`IOReport` + `ProcessInfo.thermalState` + Mach VM),
  2. Game-specific configuration management with safe atomic rollback (`UserSettings.json`, Wine env vars),
  3. Frame-time ingestion (`frames.csv`, `metal-HUD:` `OSLog`), and
  4. Automated **Performance-per-Watt (FPS/W)** and **Energy-per-Frame (mJ/frame)** benchmarking.

## 3. Features to Keep vs. Abandon
- **Keep & Prioritize:** Headless telemetry collector, game process detector, Cyberpunk 2077 (and extensible adapter) config/benchmark integration, Metal HUD `OSLog` parser, scientific A/B benchmark comparison.
- **Abandon:** Universal external FPS hooking, arbitrary GPU/CPU clock overrides, RAM/cache purging, and universal real-time mid-gameplay adaptive quality scaling.
