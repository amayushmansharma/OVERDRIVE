# 15 — Remaining Blockers & Limitations

1. **Active Gaming-Load Power Validation:** `A-08` validated `IOReport` at idle (`0.08–0.28 W` CPU, `0 W` GPU). Active `15–35 W` gaming-load calibration against `powermetrics` remains untested (deferred to Phase 3 benchmarking).
2. **Mac App Store Cyberpunk Live FPS (`A-09`):** `launchctl setenv MTL_HUD_LOGGING_ENABLED 1` produced 0 `metal-HUD` lines in a 25s startup window. Live FPS remains excluded from Phase 2 MVP.
3. **Private API Fragility:** `libIOReport.dylib` is undocumented and `macmon` (`25e08b03`) documents `Energy Model` counter-freeze spikes on macOS 27+.
4. **Hardware Temperature & Fan RPM:** Unmapped `PMU tdie*` sensors and private `AppleSMC` remain excluded.
