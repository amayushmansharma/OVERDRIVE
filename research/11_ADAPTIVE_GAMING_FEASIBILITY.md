# 11 — Adaptive Gaming Mode Feasibility Analysis

## 1. Concept Definition
The user selects a target frame rate (e.g., 30, 45, or 60 FPS) and an objective (minimum power consumption or maximum frame-time consistency). OVERDRIVE monitors telemetry and adjusts settings to maintain the target.

## 2. Technical Constraints on macOS
1. **Universal Real-Time Mutation Is Not Possible:** Without injecting into a game's process (blocked by Hardened Runtime/SIP), OVERDRIVE **cannot** dynamically change internal rendering resolution, MetalFX preset, or shadow quality while the game is actively rendering a frame.
2. **Pre-Launch vs. Runtime Settings:**
   - **Pre-Launch / Restart-Required (Verified in Cyberpunk 2077 `UserSettings.json`, `E08`):** `MaximumFPS_Value`, `Resolution`, `MetalFX`, `DynamicResolutionScaling`, `DRS_TargetFPS`, `CrowdDensity`, `VolumetricFogResolution`, `ScreenSpaceReflectionsQuality`, ray tracing toggles. Changing these on disk while the game is running does **not** apply until restart (or may be overwritten on exit).
   - **Runtime-Adjustable Externally (Limited):** Display refresh rate (`CGConfigureDisplayWithDisplayMode`: e.g., 48/60/120 Hz, `E09`), background app throttling (`taskpolicy -b` on non-game user apps), and user-approved background app closure.
3. **Why In-Game DRS Exists:** Cyberpunk 2077 already includes native `DynamicResolutionScaling` (`DRSTargetFPS`, `DRSMinimalResolutionPercentage`, `DRSMaximalResolutionPercentage`, `E07b`, `E08`) inside the engine itself—which operates at sub-frame latency, far superior to any external loop.

## 3. Realistic Architecture for "Adaptive Gaming Mode"
Instead of a fragile external real-time graphics mutator, OVERDRIVE should implement **Closed-Loop Profile Recommendation (Between-Session / Benchmark-Driven Adaptation)**:
- **During Gameplay:** Sample `IOReport` Watts, `ProcessInfo.thermalState`, Mach memory pressure, and (if available) `metal-HUD:` FPS at 1 Hz using an Exponential Moving Average (EMA, e.g., $\alpha = 0.2$) with hysteresis (require $\ge 15$–$30\text{ s}$ sustained `thermalState >= .serious` or missed FPS target before flagging).
- **Post-Session / Pre-Next-Launch:** Recommend (or apply with rollback) concrete config adjustments for the next launch—e.g., *"Thermal state reached `serious` at 28W; enabling `MaximumFPS_Value = 45` + `MetalFX = Balanced` + `48 Hz` display mode is projected to stabilize frame pacing and reduce power."*
- **Conclusion:** **Between-session adaptive profile tuning is feasible and safe; universal mid-gameplay graphics mutation is NOT feasible without per-game mod/plugin integration.**
