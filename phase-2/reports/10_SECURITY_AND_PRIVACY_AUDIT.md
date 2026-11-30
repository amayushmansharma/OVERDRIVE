# 10 — Security & Privacy Audit (Milestone 2.8)

- **Privileges & OS Protections:** Runs completely unprivileged (no `sudo`, no `SMAppService` helper, no kexts, SIP & Gatekeeper remain enabled).
- **No Shell Execution:** Zero `Process`/`system`/`popen` calls in production `Sources/`. All hardware metrics come directly from Mach/sysctl/libproc/Foundation/`dlopen`.
- **File & Path Safety:**
  - `FileStabilityChecker` uses `lstat` (rejects symlinks), enforces 64 MB CSV / 4 MB JSON bounds, and verifies pre/post `(inode, size, mtime)`.
  - `SafeOutputFileWriter` uses `O_CREAT | O_EXCL | O_NOFOLLOW` (prevents symlink attacks and accidental overwrites) and blocks writes inside `.app` bundles or Cyberpunk's container.
- **Privacy:** Zero network calls, zero analytics, zero accounts, zero hardware serials/UUIDs collected, and CLI evidence outputs redact `$HOME`.
- **Licensing & Provenance:** Zero third-party Swift packages; no code copied from GPL/external repos. Architectural inspiration for `IOReport` dynamic loading traced to `vladkens/macmon` (`25e08b03`, MIT) and `exelban/stats` (`fa4235cd`, MIT). Final project license selection left to user authorization.
