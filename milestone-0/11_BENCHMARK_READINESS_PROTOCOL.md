# 11 — Scientific Benchmark Readiness Protocol (Phase 3+)

## 1. Four Non-Interchangeable Experimental Categories
- **Category A — Equivalent Visual Quality:** Identical `UserSettings.json` & resolution; tests OS/background-workload impact.
- **Category B — Equivalent Performance:** Tests power/thermal reduction at matched FPS.
- **Category C — Quality/Performance Trade-off:** Explicitly discloses preset/resolution reductions.
- **Category D — Frame-Rate Efficiency:** Explicitly discloses lower FPS cap alongside Watts & `thermalState` reduction.

## 2. Energy-per-Frame Rules
Compute $\text{Energy per frame} = \frac{E_{\text{measured}}}{N_{\text{rendered}}}$ **only when**:
1. Power telemetry is validated under active load (not idle-only),
2. Frame counts are genuine (`COMPLETE_VERIFIED`),
3. Energy and frames span the exact same $(t_{\text{start}}, t_{\text{end}})$ interval,
4. Power domain is explicitly labeled (e.g., `CPU+GPU Energy/frame`, never "total Mac energy/frame").

## 3. Mandatory Controls
Identical game version, macOS version, graphics settings, resolution, AC power state, `thermalState == .nominal` start with $\ge 5$ min cool-down, 1 discarded shader warm-up run, $N \ge 3$ alternating runs (`A, B, A, B, A, B`), background workload log, and monitoring overhead disclosure.
