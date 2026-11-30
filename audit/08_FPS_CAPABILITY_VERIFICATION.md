# 08 — FPS & Frame-Time Capability Verification

## 1. Method Comparison Matrix

| Method | Visual FPS? | Programmatic FPS? | Individual Frame Times? | Persistent Logs? | Process-Specific? | Real-Time vs Post-Session | Non-Invasive (No Injection)? |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Metal Performance HUD (`MTL_HUD_ENABLED=1`)** | Yes | **No** (visual only) | No | No | Yes | Real-time (visual) | Yes |
| **Metal HUD Logging (`MTL_HUD_LOGGING_ENABLED=1`)** | Yes | Yes (~1 Hz `OSLog` `metal-HUD:`) | **No** (1s aggregates) | Yes (`log stream` / `OSLog`) | Yes | Real-time (~1 Hz) | Yes (**Unverified on MAS Cyberpunk**) |
| **Game-Native Benchmark (`frames.csv`, `A05`)** | In-game | **Yes** | **Yes** (exact ms per frame) | Yes (`frames.csv` + `summary.json`) | Yes | Post-session | Yes |
| **DXVK (`DXVK_HUD` / logs)** | Yes | Yes (via log) | Yes (when enabled) | Optional | Yes (Wine) | Real-time / Post | Yes (config at launch) |
| **Display Refresh (`CGDisplay`) / `ScreenCaptureKit`** | No | **Invalid** (compositor/panel rate) | **No** | N/A | No | N/A | **REJECTED** |
| **Instruments / `xctrace`** | Yes | Post-trace | Yes | `.trace` | Yes | Post-session | Requires full Xcode (`A01`: unavailable) |

## 2. Cyberpunk Live Verification Protocol (Pending User Approval)
Because Phase 1.5 prohibits launching Cyberpunk 2077 without explicit user approval, live Metal HUD `OSLog` verification is **PENDING USER APPROVAL** (`22_PENDING_USER_APPROVALS.md`).
- **Proposed Test:** Run `log stream --predicate 'eventMessage BEGINSWITH "metal-HUD"' --style compact` in Terminal while launching Cyberpunk 2077 with `launchctl setenv MTL_HUD_ENABLED 1` and `MTL_HUD_LOGGING_ENABLED 1`, then run one built-in benchmark and reset `launchctl setenv ... 0`.
