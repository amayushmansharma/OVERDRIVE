# 22 — Consolidated Pending User Approvals

The following two verification experiments were **NOT EXECUTED** in Phase 1.5 because they require elevated privileges (`sudo`) or launching Cyberpunk 2077:

1. **Approval Request `A-08`: `IOReport` vs. `powermetrics` Calibration (5 seconds, requires `sudo`)**
   - **Purpose:** Cross-check `IOReport` `Energy Model` (`CPU Energy` mJ, `GPU Energy` nJ, `DRAM` mJ) against Apple's official `powermetrics`.
   - **Exact Proposed Command:**
     ```bash
     sudo powermetrics -i 1000 -n 5 --samplers cpu_power,gpu_power,thermal -o /tmp/overdrive_pm_cal.txt
     ```
     *(Run simultaneously with a 5-second `ioreport_deep_probe.py` sample; `/tmp/overdrive_pm_cal.txt` deleted after copying redacted output to `audit/evidence/`.)*

2. **Approval Request `A-09`: Live Cyberpunk 2077 `MTL_HUD_LOGGING_ENABLED=1` Test (requires launching Cyberpunk 2077)**
   - **Purpose:** Verify whether Mac App Store `Cyberpunk2077.app` honors `MTL_HUD_ENABLED=1 MTL_HUD_LOGGING_ENABLED=1` and emits `metal-HUD:` lines to `OSLog`.
   - **Exact Proposed Protocol:**
     1. Start `log stream --predicate 'eventMessage BEGINSWITH "metal-HUD"' --style compact`
     2. Set `/bin/launchctl setenv MTL_HUD_ENABLED 1` and `/bin/launchctl setenv MTL_HUD_LOGGING_ENABLED 1`
     3. Launch `/Applications/Cyberpunk2077.app` for 15 seconds (or 1 built-in benchmark), then quit cleanly.
     4. Reset `/bin/launchctl setenv MTL_HUD_ENABLED 0` and `/bin/launchctl setenv MTL_HUD_LOGGING_ENABLED 0`.
