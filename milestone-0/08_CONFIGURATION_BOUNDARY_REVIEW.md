# 08 — Configuration Boundary Review

- **Boundary:** Discovering `UserSettings.json` (`E08`) does **not** prove external modification is safe, supported, or effective. No config files were modified in Milestone 0.
- **Phase 2 Scope Decision:** **All configuration-writing features are moved outside the initial Phase 2 scope.** Phase 2 MVP is strictly **read-only** (`overdrive bench parse`, `overdrive bench compare`, `overdrive telemetry`, `overdrive games detect`).
- **Future Adapter Design Requirements (Phase 3+ only, if separately approved):** Explicit user authorization, game-closed verification, schema/version check, SHA-256 original-file hashing, backup creation, atomic replacement (`replaceItemAt`), permission preservation, concurrent modification detection, post-write verification, rollback, crash recovery, and iCloud Drive sync conflict handling.
