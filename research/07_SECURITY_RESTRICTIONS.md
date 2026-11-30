# 07 — Apple Security Restrictions & Distribution Architecture

## 1. Security Mechanisms on Target System (`E01`)
- **System Integrity Protection (SIP):** `enabled`. Blocks modification of `/System`, `/usr`, `/bin`, `/sbin`, kernel extensions, and restricts `task_for_pid()` / Mach task port attachment to third-party processes.
- **Signed System Volume (SSV):** Cryptographically seals the macOS system volume at boot; cannot be modified even as `root`.
- **Gatekeeper:** `assessments enabled`. Requires Developer ID signing + Apple **Notarization** for clean user distribution outside the Mac App Store.
- **Hardened Runtime & Library Validation:** Required for notarization; blocks `DYLD_INSERT_LIBRARIES` injection and unsigned memory-mapping (`MAP_JIT` without entitlement) in both OVERDRIVE and target games.
- **App Sandbox:** Restricts filesystem access to the app's container and user-selected files. **Critical finding:** An App-Sandboxed app (e.g., Mac App Store distribution) **cannot** freely read `~/Library/Containers/com.cdprojektred.cyberpunk/.../UserSettings.json` without explicit user-granted `NSOpenPanel` security-scoped bookmarks, and cannot run `libproc` across arbitrary user processes freely.
- **Transparency, Consent, and Control (TCC):** Protects `~/Documents`, `~/Desktop`, Screen Recording, Accessibility, and App Data containers.
- **Root Privileges vs. Hardware Access:** Even `root` (`sudo`) **cannot** bypass SIP, SSV, or Apple Silicon secure enclave/firmware locks (`E09` vs `E10`: `root` unlocks `powermetrics`, `renice < 0`, and `proc_pidinfo` on system PIDs, **not** GPU clock/voltage control or arbitrary Hardened-Runtime code injection).

---

## 2. Viable Distribution Architectures for OVERDRIVE

| Architecture | Feasibility | Pros | Cons | Recommendation |
| :--- | :--- | :--- | :--- | :--- |
| **Native CLI Utility (Unsandboxed, Developer ID Signed + Notarized)** | **High** | Full `IOReport` (sudoless), `libproc` (user PIDs), `OSLog`, and user-approved access to game config containers | Terminal UX; TCC prompt if accessing protected folders | **Phase 2 Choice** |
| **Menu Bar / Desktop App (Unsandboxed, Notarized)** | **High** | Native SwiftUI UX + same telemetry as CLI | Scope creep risk in Phase 2 | **Phase 3+ Choice** |
| **App Store Sandboxed App** | **Low** | Easy store distribution | Blocks `libproc` process scanning, blocks `IOReport` private dylib review, complicates game container access | **Rejected** |
| **Privileged `SMAppService` Helper (`root`)** | **Optional** | Enables `powermetrics` / `renice < 0` | High security surface, requires admin password | **Defer; only if `IOReport` proves insufficient** |
