# 11 — Cyberpunk 2077 Configuration Research Audit

## 1. Verified Configuration Profile (`E06`, `E08`)
- **Location:** `~/Library/Containers/com.cdprojektred.cyberpunk/Data/Library/Application Support/CD Projekt Red/Cyberpunk 2077/UserSettings.json`
- **Format:** Plain JSON (`version: 140`), grouped by `/video/display`, `/graphics/presets`, `/graphics/advanced`, `/graphics/raytracing`, `/gameplay/performance`.
- **Cloud Sync Note (`E05`):** Container includes `iCloud~com~cdprojektred~cyberpunk` (`Mobile Documents`), meaning saves/settings may sync across Macs if iCloud Drive is enabled.
- **Runtime vs. Restart:** Modifying `UserSettings.json` on disk while `Cyberpunk2077` is running does **not** mutate live settings and risks being overwritten when the game exits.

## 2. Proposed Future Configuration Adapter Contract (Not Implemented)
1. **Game-Running Guard:** Refuse all writes if `com.cdprojektred.cyberpunk` is running (`NSWorkspace` + `libproc`).
2. **Schema & Version Validation:** Assert `version == 140` and preserve all unknown keys/groups verbatim.
3. **Original Preservation & Backup:** Create `<file>.overdrive.orig.bak` (once) and `<file>.overdrive.pre.bak` with SHA-256 verification before any write.
4. **Concurrent Modification Detection:** Check file mtime/SHA-256 immediately before `FileManager.replaceItemAt` (atomic rename).
5. **Rollback & Unsupported Keys:** Provide one-command `rollback` and fail closed on unknown setting types/enums.
