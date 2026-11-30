# OVERDRIVE — Universal Apple Silicon Gaming Application Architecture & Phase 4–7 Roadmap

**Status:** Phase 3 finalizing via bounded 2-run exploratory **E3-06** pilot (`AWAITING_APPROVAL`).
**Product Mandate:** Build **OVERDRIVE** as a **universal, standalone Apple Silicon macOS gaming intelligence and optimization application** packaged as a `.dmg` with **zero Terminal dependency** for end users — not a Cyberpunk-only utility and not an endless academic benchmark harness.

---

## 1. Universal Core Architecture (All Games Supported Out of the Box)

OVERDRIVE cleanly separates **Universal Runtime Features** (compatible with any Mac game or emulator) from **Game-Specific Adapters** (verified config & benchmark schema support):

### 1.1 Supported Game Runtimes & Discovery Tiers
| Runtime / Source | Discovery & Attachment Mechanism | Tiered Capabilities |
| :--- | :--- | :--- |
| **Native macOS Games** | `NSWorkspace`, App Bundle IDs, Info.plist inspection | Auto-detect + universal monitoring + Session Readiness |
| **Steam macOS Titles** | Steam app manifest / `steamapps` + child executable PID tracking | Auto-detect + universal monitoring + Session Readiness |
| **Wine / CrossOver / Whisky** | Bottle prefix scanning + Wine/wineserver/D3DMetal/GPTK child process resolution | Auto/manual PID attach + memory/CPU/thermal/power tracking |
| **Emulators** *(Dolphin, RPCS3, Ryujinx, PCSX2, RetroArch, etc.)* | Emulator bundle + active guest/process detection | Universal monitoring + frame-pacing/thermal alerts |
| **Unsupported / Custom Games** | **Manual Game / Window / Process Selection** inside SwiftUI UI | Receives **100% of compatible system-level features** |

### 1.2 Universal System-Level Features (Available Even for Unsupported Games)
1. **Live Telemetry Engine:** System CPU, per-core balance, target process CPU & memory footprint (`libproc` PID + microsecond start-time identity guard), unified memory pressure & swap, coarse `thermal.state` (`nominal`/`fair`/`serious`/`critical`), AC vs battery / Low Power Mode, and verified filtered 2-channel `IOReport` CPU+GPU power on supported builds (`Mac17,2` / OS build `25G332` verified; honest `unavailable`/capability status on unverified hardware).
2. **Evidence-Based Session Readiness Check (Advisory Only):** Pre-launch and live checks surfacing AC power, Low Power Mode, thermal carryover (`fair`/`serious`), unified memory pressure (`warn`/`critical`) + swap activity, and sustained background CPU overhead. Strictly read-only diagnostic guidance — **no placebo RAM cleaners (`purge`), no automatic background process killing, no fabricated FPS gain claims**.
3. **Thermal & Power Guardrails:** Real-time detection of thermal transitions (`nominal -> fair -> serious -> critical`) and run-to-run history.
4. **Universal Comparison & CSV/Log Importer:** Compare clean vs adjusted runs, enforce noise-floor rules (`CV%` / `2*CV%`), and import standard frame-time logs where available.

### 1.3 Game-Specific Adapters (Extensible Swift Protocol)
- Adapters (`GameAdapter`) add verified deep intelligence strictly when schemas are validated:
  - **Config Snapshot & Diffing:** e.g., Cyberpunk 2077 `UserSettings.json` canonical hashing and safe profile backups/restoration.
  - **Built-In Benchmark Parsing:** e.g., Cyberpunk `frames.csv` / `summary.json` parser separating rendered vs FSR3-generated presentation FPS.
  - **Verified Profile Recommendations:** Evidence-backed adjustments (never speculative registry/kernel hacks).

---

## 2. Phase 3 Closure & Honest Experiment Accounting
- **Completed:**
  - `E3-01`: Active-load `IOReport` vs `powermetrics` CPU/GPU cross-validation (`CONDITIONAL PASS`, `CROSS_VALIDATED_ON_TESTED_CYBERPUNK_LOAD`).
  - `E3-02`: 3-run baseline noise floor characterization (`COMPLETE`, rendered avg FPS `CV = 0.223%`, `1% low` `CV = 2.813%`).
  - `E3-03`: Background contention & Session Readiness study (`COMPLETE` with `2` valid trials + `1` preserved `thermal_not_nominal:fair` abort; no meaningful FPS degradation observed under tested session load).
- **Prepared Final Pilot (`AWAITING_APPROVAL`):**
  - `E3-06`: **2-run exploratory FPS-cap efficiency pilot** (`1` baseline `uncapped_240` vs `1` `cap_60`, `--experimental-power`, `no sudo`, settings restored afterward).
- **Explicitly Deferred (NOT Completed):**
  - `E3-04` (*5-arm Configuration Sensitivity Matrix, 15 runs*): **`DEFERRED`** — excessive multi-arm sweep unnecessary before building the consumer product.
  - `E3-05` (*15–20 min Thermal Soak Series*): **`DEFERRED`** — real-time `thermal.state` elevation in `E3-03 r3` validated thermal monitoring safely without synthetic soak runs.

---

## 3. Execution Roadmap Post-E3-06 (No Terminal Dependency)
1. **Phase 4 — Optimization Intelligence Engine:** Implement `SessionReadinessAdvisor` (advisory rules from `E3-02`/`E3-03`), universal runtime adapters (Native/Steam/Wine/CrossOver/Whisky/Emulators + manual process picker), `ProfileRecommender`, and noise-floor-aware comparison engine in Swift.
2. **Phase 5 — Security & Privacy Audit:** Audit entitlements, file-descriptor/symlink safety, App Sandbox vs direct-DMG file permissions, zero shell command injection, clean IPC/in-process Swift module boundaries, and cryptographic integrity checks.
3. **Phase 6 — Native SwiftUI Application (`OVERDRIVE.app`):** Build the full desktop app using the OVERDRIVE visual design system (`Obsidian` / `Graphite` / `Smoked Glass` / `Electric Violet`, `Dashboard`, `Readiness`, `Games`, `Benchmarks`, `Comparisons`, `Profiles`, `Reports`), with 100% GUI workflows and zero Terminal dependency.
4. **Phase 7 — Standalone `.dmg` Installer Packaging:** Bundle universal/arm64 `OVERDRIVE.app`, app icon, clean drag-to-Applications DMG layout, codesign/verification checks, and clean-user launch verification.
