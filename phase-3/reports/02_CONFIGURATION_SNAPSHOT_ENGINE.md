# OVERDRIVE Phase 3 — Configuration Snapshot & Comparability Engine (`OD-P3-01`)

## Motivation
Cyberpunk 2077 `summary.json` omits critical visual/performance parameters (or cannot detect when an experimental setting outside its schema changed, or if a file was edited between benchmark start and end). Reproducible Phase 3 comparisons require cryptographic verification of `UserSettings.json` before and after every measured trial.

## Implementation (`Sources/OverdriveBenchmark/Validation/ConfigurationSnapshot.swift`)
1. **Bounded, Symlink-Safe File Ingestion:** Reads `UserSettings.json` via `FileStabilityChecker.readStableUTF8(atPath:maxBytes:)` (`O_NOFOLLOW`, `fstat` pre/post checks, 8 MiB ceiling), failing on symlinks or concurrent mid-read mutations.
2. **Strict JSON Parsing:** Uses `StrictJSONParser.parse` to reject duplicate keys, non-finite floats, and malformed types.
3. **Exact Group & Option Extraction:**
   - Captures `/video/display`, `/graphics/presets`, `/graphics/raytracing`, `/graphics/advanced` (explicitly handling the game's literal typo key `GlobaIlluminationRange`), `/graphics/basic`, `/graphics/performance`, `/gameplay/performance`, and `/brightness`.
   - Preserves any unrecognized rendering/unknown groups/options rather than silently dropping them, excluding only explicitly categorized non-rendering groups (controls, key bindings, audio, accessibility, UI HUD layout).
4. **Triple SHA-256 Fingerprint (`CommonCrypto` `CC_SHA256`):**
   - `raw_file_sha256`: Byte-exact SHA-256 of the file on disk.
   - `canonical_settings_sha256`: Deterministic hash of sorted rendering, display, performance, and unknown groups/options. Audio/control changes do not false-trigger visual drift, while any unknown option change invalidates equality.
   - `full_canonical_sha256`: Canonical hash over all groups in `UserSettings.json`.
5. **Typed Graphics Summary & Diff Engine:**
   - Surfaces typed summary fields (`Resolution`, `ResolutionScaling`, `FSR2`, `FSR3`, `MetalFX`, `FSR3_FrameGeneration`, `FrameGeneration`, `DynamicResolutionScaling`, `DRS_TargetFPS`, `MaximumFPS_OnOff`, `MaximumFPS_Value`, `CrowdDensity`, `RayTracing`, `GlobaIlluminationRange`, etc.).
   - `CyberpunkConfigSnapshot.diff(from:to:)` emits exact `[ConfigOptionDiff]` entries for audit logs.

## Observed Live Baseline Snapshot (Read-Only Preflight `2026-11-30T14:04:13Z`)
- **Settings Schema Version:** `140` (`49,334` bytes, non-modified read-only check)
- **`raw_file_sha256`:** `dbfd9d5e555a8cdf1c8e3dd37200ebe3156dfb99b89572f02a9f10d989089a3b`
- **`canonical_settings_sha256`:** `05abcb421f36d76d3814e51c572dea40aafa1aed39b1dafa375e17d7faf25004`
- **`full_canonical_sha256`:** `c037150823aaa26b4c071ccb7f80b4f25da66cfda51112a9acfd67b77bc117d8`
- **Active Host Settings Currently On Disk:** `Resolution=1800x1125`, `WindowMode=Fullscreen`, `VSync=Off`, `MaximumFPS=On (240)`, `QuickPresets=Custom`, `ResolutionScaling=FSR2 (Auto)`, `FrameGeneration=FSR3 (FSR3_FrameGeneration=true)`, `DynamicResolutionScaling=false`, `CrowdDensity=Medium`, `RayTracing=false`, `GlobaIlluminationRange=High`.
- *Important experimental observation:* Current disk configuration differs from the historical `2026-11-15` benchmark (`2048x1280`, `MetalFX`, `FSR3_FrameGeneration=false`); all Phase 3 comparisons must baseline freshly captured Phase 3 runs rather than comparing blindly against the historical file.
