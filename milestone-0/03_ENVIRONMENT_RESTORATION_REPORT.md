# 03 — Environment Restoration Report (A-09)

**Raw Evidence:** `milestone-0/evidence/A09/A09_env_restoration.txt`

| Variable | Before A-09 (`12:34:38Z`) | During A-09 | After A-09 (`12:35:10Z`) | Restoration Verified? |
| :--- | :--- | :--- | :--- | :--- |
| `MTL_HUD_ENABLED` | `<ABSENT>` (unset) | `1` | `<ABSENT>` (`launchctl unsetenv`) | **YES** |
| `MTL_HUD_LOGGING_ENABLED` | `<ABSENT>` (unset) | `1` | `<ABSENT>` (`launchctl unsetenv`) | **YES** |

- **Processes:** `Cyberpunk2077` (`PID 17497`) terminated cleanly; `log stream` collector stopped; zero unrelated processes touched.
