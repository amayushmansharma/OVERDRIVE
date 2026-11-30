# 02 — Experiment A-09: Cyberpunk 2077 Live Metal HUD FPS Verification

**Experiment ID:** `A-09` (`milestone-0/probes/run_a09_live_fps.sh`)  
**Window (UTC):** `2026-11-30T12:34:38Z` → `2026-11-30T12:35:10Z`  
**Raw Evidence:** `milestone-0/evidence/A09/A09_metal_hud_raw.log`, `A09_process_info.txt`, `A09_env_restoration.txt`

## 1. Execution Summary
1. Verified `/Applications/Cyberpunk2077.app` (`2.3.3`, `com.cdprojektred.cyberpunk`, Mac App Store `_MASReceipt`, native `arm64`) was not running.
2. Started `/usr/bin/log stream --predicate 'eventMessage CONTAINS "metal-HUD"' --style compact` prior to launch.
3. Set `MTL_HUD_ENABLED=1` and `MTL_HUD_LOGGING_ENABLED=1` via `/bin/launchctl setenv`.
4. Launched `Cyberpunk2077.app` (`PID 17497`), observed for 25 seconds, then closed cleanly via `osascript` quit (`Cyberpunk2077: NOT RUNNING`).

## 2. Observed Result & Analysis
- **`A09_metal_hud_raw.log`:** Captured **0 `metal-HUD` log lines** (only the `log stream` filter header).
- **Possible Causes (Cannot Be Distinguished Without Further Interactive Testing):**
  1. Mac App Store App Sandbox (`_MASReceipt`) may block or strip `launchctl setenv` inheritance for `MTL_HUD_*` variables.
  2. 25 seconds of startup/splash/menu may not have reached active Metal 3D scene rendering, or `log stream` without `--info`/`--debug` may filter Metal HUD info-level messages.
- **Individual Live Frame Times:** **Unavailable.**

## 3. A-09 Verdict
**`INCONCLUSIVE`** (Live FPS is **excluded** from the initial Phase 2 MVP; post-benchmark `frames.csv` + `summary.json` analysis remains the verified FPS pathway).
