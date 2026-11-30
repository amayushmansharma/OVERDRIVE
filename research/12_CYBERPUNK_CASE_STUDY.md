# 12 — Cyberpunk 2077 (macOS Native) Case Study

All findings below were verified read-only on `/Applications/Cyberpunk2077.app` and its local container (`E02`, `E05`, `E06`, `E07`, `E07b`, `E08`). No game files, configs, or saves were modified, and the game was not launched.

---

## 1. Binary & Platform Profile (`E05`)
- **Distribution:** Mac App Store (`_MASReceipt` present), Bundle ID `com.cdprojektred.cyberpunk`, Version `2.3.3` (internal `gameVersion: "2.31"` in `summary.json`).
- **Architecture:** Native `Mach-O 64-bit executable arm64` (zero Rosetta overhead).
- **Linked Frameworks:** `Metal.framework`, `MetalFX.framework`, `MetricKit.framework`, `GameKit.framework`, `GameController.framework`, `CoreHaptics.framework`, `IOKit.framework`.
- **Metal Memory Budget (`E07b`, `E09`):** `gpuMemory: 12124` MB (matches `MTLDevice.recommendedMaxWorkingSetSize` on 16 GB M5).

---

## 2. Configuration & Benchmark Storage (`E06`, `E07`, `E08`)
Because it is a Mac App Store app, all user data resides in the App Sandbox container:
`~/Library/Containers/com.cdprojektred.cyberpunk/Data/Library/Application Support/CD Projekt Red/Cyberpunk 2077/`
- **Configuration File:** `UserSettings.json` (JSON, `version: 140`). Key tunable groups verified in `E08`:
  - `/video/display`: `WindowMode`, `Resolution` (e.g., `1800x1125`), `VSync`, `MaximumFPS_OnOff`, `MaximumFPS_Value` (e.g., `240`).
  - `/graphics/presets`: `ResolutionScaling` (`Off`, `FSR2`, `FSR3`, `MetalFX`), `MetalFX` (`Auto`, `Quality`, `Balanced`, `Performance`, `Dynamic`), `FSR3_FrameGeneration` (`bool`), `DynamicResolutionScaling` (`bool`), `DRS_TargetFPS`, `DRS_MinResolution`, `DRS_MaxResolution`, `TextureQuality` (`Low`, `Medium`, `High`).
  - `/gameplay/performance`: `CrowdDensity` (`Low`, `Medium`, `High`).
  - `/graphics/advanced`: `VolumetricFogResolution`, `VolumetricCloudsQuality`, `ScreenSpaceReflectionsQuality`, `AmbientOcclusion`, `CascadedShadowsResolution`, `LODPreset`, etc.
  - `/graphics/raytracing`: 7 options.
- **Shader Cache:** `cache/ccs_cache/` (must be preserved by OVERDRIVE).
- **Built-in Benchmark Output (`benchmarkResults/benchmark_<timestamp>/`):**
  - `summary.json`: Exact metadata (`renderWidth`, `renderHeight`, `presetName`, `MFXEnabled`, `DRSEnabled`, `averageFps`, `minFps`, `maxFps`, `time`, `frameNumber` = 3163 frames in ~64.23s).
  - `frames.csv`: Per-frame ground truth (`Frame index, Frame time (ms), FSR3 Frame Generation (ms), CPU memory (MB), GPU memory (MB)`).

---

## 3. Suitability as Initial Benchmark Platform
**Excellent.** Cyberpunk 2077 provides deterministic built-in benchmark runs (`frames.csv` + `summary.json`) and clean JSON configuration (`UserSettings.json`). **Key caveats for Phase 2:**
1. Config changes require a game restart (do not edit `UserSettings.json` while the game is running).
2. Because it is Mac App Store sandboxed, Phase 2 must verify whether `open -a Cyberpunk2077 --env MTL_HUD_LOGGING_ENABLED=1` passes environment variables into the sandboxed process.
3. Accessing `~/Library/Containers/com.cdprojektred.cyberpunk/` from an unsandboxed CLI requires macOS TCC permission if enforced; read-only/atomic backup workflows must handle `EPERM` gracefully.
