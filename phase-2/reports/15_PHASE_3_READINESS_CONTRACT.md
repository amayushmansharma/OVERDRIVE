# 15 — Phase 3 Readiness Contract (Proposed, Not Executed)

1. **Objective:** Conduct controlled, reproducible gaming benchmark trials on Cyberpunk 2077 and calibrate active-load `IOReport` power telemetry to evaluate whether any optimization (background workload control, frame-rate capping, quality presets) yields measurable efficiency gains.
2. **Required Explicit User Approvals Before Phase 3 Starts:**
   - Approval to run active-load `sudo powermetrics` vs `overdrive telemetry --experimental-power` during one Cyberpunk benchmark run.
   - Approval to launch Cyberpunk 2077 for $N \ge 3$ alternating benchmark trials per experimental category.
   - Separate approval if any Phase 3 prototype tests safe atomic `UserSettings.json` profile switching.
3. **Experimental Controls & Stop Conditions:**
   - AC power connected, Low Power Mode off, identical macOS/game versions, 1 discarded shader warm-up run, $\ge 5$ min thermal cool-down to `thermal.state == "nominal"` between runs, $N \ge 3$ alternating runs (`A, B, A, B, A, B`), reporting Median + IQR / Mean $\pm$ SD.
   - **Stop immediately** if `thermal.state` reaches `critical` or the game crashes/hangs.
4. **Four Strict Comparison Categories:** Category A (equivalent quality), Category B (equivalent performance), Category C (quality/FPS trade-off), Category D (FPS cap efficiency). Energy-per-Frame computed only after active-load `IOReport` validation over synchronized $(t_{\text{start}}, t_{\text{end}})$ intervals.
