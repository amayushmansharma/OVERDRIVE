# OVERDRIVE Phase 3 — Hardware Preflight, Thermal & Safety Protocol (Milestone 3.2)

## Hardware & Environment Preflight Snapshot (`phase-3/evidence/preflight_snapshot.json`)
Captured read-only at `2026-11-30T14:04:13Z`:

| Check | Verified Value | Status |
| :--- | :--- | :---: |
| Host Model / Chip Architecture | `Mac17,2` / `arm64` (10 physical / 10 logical cores) | PASS |
| Memory / Page Size | `17,179,869,184` B (16.0 GB) / `16,384` B | PASS |
| macOS Version & Build | `Version 26.7.2 (Build 25G332)` (Kernel `25.6.0`) | PASS |
| Power Supply & Battery | `Now drawing from 'AC Power'` (`90%; AC attached; not charging present: true`) | PASS |
| Low Power Mode | `lowpowermode 0` | PASS |
| Idle Thermal State | `nominal` (`0`) | PASS |
| Available Disk Space | `428.43 GB` free | PASS |
| Cyberpunk 2077 Status | `installed_not_running` (`/Applications/Cyberpunk2077.app`) | PASS |
| Existing Benchmark Inventory | `benchmark_2026-11-15_15-09-42` (1 existing run, untouched) | PASS |
| `UserSettings.json` Canonical SHA-256 | `05abcb421f36d76d3814e51c572dea40aafa1aed39b1dafa375e17d7faf25004` | PASS |

## Mandatory Thermal, Power & Integrity Protocol for All Phase 3 Runs
1. **AC Power Lock:** All runs require AC charger attached and `lowpowermode == 0`. Battery fallback immediately marks the trial `INVALIDATED`.
2. **Pre-Trial Thermal Gate:** Every trial except `E3-05` (intentional thermal soak) requires `thermal.state == nominal (0)` prior to launch. Minimum **120-second cooldown** (extended to **300 seconds** after `E3-05` soak or if `thermal.state >= serious`) until `thermal.state == nominal` stabilizes.
3. **Trial Interleaving:** Multi-arm experiments (`E3-02`, `E3-03`, `E3-04`, `E3-06`) interleave conditions (`ABC / CBA / ABAB`) rather than running one condition in a contiguous cold/hot block.
4. **Pre/Post Configuration Lock:** `capture_cyberpunk_config_snapshot` runs immediately before and immediately after each benchmark run. Any unintended mismatch in `canonical_settings_sha256` marks the trial `INVALIDATED`.
5. **Process Identity Continuity:** Telemetry tracks Cyberpunk 2077 PID + `(start_time_sec, start_time_usec)`. Any crash, relaunch, or PID reuse invalidates the trial.
6. **Privilege & Safety Boundaries:**
   - Never modify `UserSettings.json` silently or bypass SIP/Gatekeeper.
   - Never invoke `sudo` without explicit per-experiment user authorization (`E3-01` bounded request only).
   - Never compute `energy_per_frame_joules` until `E3-01` validates active-load power agreement.
