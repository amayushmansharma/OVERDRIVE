# 12 — Game Detection Verification

**Experiment ID:** `A-07` (`audit/probes/game_detection_probe.swift` → `audit/evidence/A07_game_detection.txt`, SHA-256: `639e6bdd953a0f2be35aa606b096e3bcda7fae0944a1cfaea91ca57c68b1d899`)  
**Exit Status:** `0`

## 1. Verified Detection Signals
Using `NSWorkspace.shared.runningApplications` + `libproc` (`proc_pidpath`, `proc_pidinfo` `PROC_PIDTBSDINFO`), `A-07` enumerated `63` running applications without root and extracted:
- `bundleIdentifier` (e.g., `com.jetbrains.intellij`, `com.brave.Browser`)
- `executablePath` (`proc_pidpath`)
- `ppid` (`pbi_ppid`) and **process start timestamp** (`pbi_start_tvsec`)
- `isActive` (foreground status)

## 2. Disambiguation & PID Reuse Rules
- **Never match by process name alone** (e.g., helper processes or unrelated CLI tools can share names).
- **Native Games:** Match `(bundleIdentifier, executablePath)` against an adapter registry (e.g., `com.cdprojektred.cyberpunk` → `/Applications/Cyberpunk2077.app/Contents/MacOS/Cyberpunk2077`), distinguishing the game from launchers (`com.valvesoftware.steam`) or crash reporters.
- **Wine / Compatibility Layers:** `wine64-preloader` / `wineserver` require `proc_pidargs` (`KERN_PROCARGS2` via `sysctl`) inspection to read the Windows `.exe` argument.
- **PID Reuse Protection:** Track `(pid, pbi_start_tvsec)` pairs; if `start_tvsec` changes or `proc_pidinfo` returns `ESRCH`, treat as a new session/exit.
