# 03 — Game Detection & Process Identity Engine (Milestone 2.3)

**Status:** **Verified**  
**Raw Evidence:** `phase-2/evidence/cli/cli_outputs.txt` (`overdrive games detect`)

## 1. Implementation (`OverdriveGames`)
- **`GameRegistry.swift`:** Contains only verified Cyberpunk 2077 integration (`com.cdprojektred.cyberpunk`, executable `Cyberpunk2077`, dynamic `homeDirectoryForCurrentUser` container benchmark path).
- **`GameDetector.swift`:** Combines `NSWorkspace.shared.runningApplications` (headless, zero windows) with `od_read_process_path` and `od_read_process_bsdinfo` (`ppid`, `start_tvsec`).
- Distinguishes `running`, `installed_not_running`, `not_running`, and `identity_uncertain` (e.g., name-only matches without verified bundle ID or multiple matching processes).

## 2. Verification
- `OverdriveGamesTests` (`4/4` tests) pass.
- Live `overdrive games detect` on host confirmed `Cyberpunk 2077 [cyberpunk2077]: installed_not_running (pid=none, confidence=high)` without launching the game.
