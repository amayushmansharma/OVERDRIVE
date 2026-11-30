# 06 — Real Optimization Mechanisms vs. Placebo Practices

## 1. Legitimate, Evaluable Mechanisms

| Mechanism | How It Works | macOS Permits? | Privileges | Reversible? | Stability / Side-Effect Risk | Measurable Benefit Plausible? | Verification Experiment |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Background Workload Detection & User-Approved Suspension** | Identify high-CPU/RAM user apps (`libproc`, `NSWorkspace`); prompt user to quit/pause (`SIGTERM`) or `taskpolicy -b` | **Yes** (user-owned apps) | None | **Yes** | Low (user-approved only; never touch system daemons) | **Yes** on 16 GB UMA when browsers/IDEs consume >3–4 GB or >10% CPU | Compare 1% low FPS & swapins with heavy browser open vs closed |
| **macOS Game Mode Verification** | Automatic OS feature in fullscreen; boosts game thread QoS, GPU priority, Bluetooth polling | **Yes** (built-in) | None | **Yes** | None | **Yes** (verified by Apple WWDC) | Compare windowed vs fullscreen Cyberpunk benchmark |
| **Game-Specific Pre-Launch Config Tuning** | Modify `UserSettings.json` (e.g., MetalFX Quality/Balanced, CrowdDensity, VolumetricFog, MaxFPS) with atomic backup | **Yes** (user container) | None | **Yes** (backup/restore) | Low (validated JSON schema) | **High** (largest real-world FPS & Watt impact) | Controlled A/B benchmark runs (`frames.csv` + `IOReport` Watts) |
| **Frame-Rate Limiting (`MaximumFPS_Value`)** | Cap FPS at 30/40/45/60 inside game config to reduce GPU utilization and SoC power | **Yes** (via game config) | None | **Yes** | None | **High** for power/thermals (trades ceiling FPS for Watts & quiet fans) | Compare uncapped vs 45/60 FPS cap: Watts, thermalState, frame-time variance |
| **Display Refresh Rate Alignment** | Match `CGDisplayMode` (e.g., 60 Hz or 48 Hz vs 120 Hz ProMotion, `E09`) to frame cap for even pacing | **Yes** (`CGConfigureDisplayWithDisplayMode`) | None | **Yes** | Low (restore on exit) | **Medium** (improves frame pacing at 30/48/60 FPS) | Measure frame-time variance at 48 Hz / 60 Hz vs 120 Hz |
| **Shader Cache Preservation** | Protect `ccs_cache` (`E06`) / Metal shader caches from cleanup tools | **Yes** | None | **Yes** | None | **Yes** (prevents cold-start shader stutter) | Compare cold cache vs warm cache first-run 1% lows |
| **Low Power Mode Detection** | Warn user if `ProcessInfo.isLowPowerModeEnabled == true` (`E09`) before gaming | **Yes** (read-only) | None | N/A | None | **Yes** (prevents accidental 30–50% perf cap) | Compare Low Power Mode On vs Off |
| **Compatibility-Layer Env Config** | Set `MTL_HUD_ENABLED`, `D3DM_*`, `DXVK_*` per-bottle/launch | **Yes** | None | **Yes** | Low | **Yes** (diagnostic & translation tuning) | Benchmark with/without specific flags |

---

## 2. Permanently Rejected Placebo & Harmful Practices

- **Arbitrarily Clearing RAM / `purge`:** Evicts macOS's Unified Buffer Cache (file-backed pages), causing immediate asset-streaming stutters and NVMe thrashing.
- **Killing Essential System Processes:** Terminating `WindowServer`, `kernel_task`, `launchd`, or `mds` destabilizes macOS or triggers immediate respawn spikes.
- **Disabling Security Services:** Turning off SIP, Gatekeeper, or XProtect exposes the user to malware for zero gaming gain.
- **Undocumented `sysctl` Tweaks:** Network/VM `sysctl` cargo-culting from Linux/FreeBSD has no proven FPS benefit on Apple Silicon XNU.
- **Fake Claims:** "Unlocking extra GPU cores", "expanding 16 GB unified memory", "universal +30% FPS boost", or fabricating optimization percentages.
