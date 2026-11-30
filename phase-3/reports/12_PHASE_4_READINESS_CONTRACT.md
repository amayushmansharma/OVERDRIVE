# OVERDRIVE — Phase 4 Readiness Contract: Universal Optimization Engine & Standalone Native macOS Application

**Date:** `2026-11-30`
**Baseline:** Phase 2 Native Swift Engine (`0.1.0-alpha.1`) + Phase 3 Hardware/Experimental Verification (`E3-01`..`E3-06`)
**Next Execution Track:** **Phase 4** (Universal Optimization Intelligence Engine) -> **Phase 5** (Security Audit) -> **Phase 6** (Native SwiftUI App) -> **Phase 7** (Standalone `.dmg` Installer)

---

## 1. Core Architectural Principle: Universal Apple Silicon Gaming Application

OVERDRIVE is architected as a **universal, standalone macOS Apple Silicon gaming application** — NOT a Cyberpunk 2077 utility and NOT a Terminal-driven developer tool:
- **Zero Terminal Dependency:** Every discovery, monitoring, readiness check, profile comparison, and report export runs directly inside the native SwiftUI `OVERDRIVE.app`.
- **No Placebo Optimizations:** Zero `purge` RAM cleaners, zero automatic background app killers, zero unverified sysctl/kernel tweaks, and zero fabricated FPS gain numbers.
- **Strict Unsupported-Game Guarantee:** Every unsupported or newly released game still receives **100% of compatible system-level features** out of the box.

---

## 2. Universal Runtime Discovery & Game Adapter Architecture (`OverdriveGames` -> `OverdriveIntelligence`)

### 2.1 Multi-Runtime Game & Session Support
| Runtime Category | Target Resolution & Process Matching | Supported Features |
| :--- | :--- | :--- |
| **Native macOS Games** | `NSWorkspace`, Bundle ID + executable + `start_time_sec`/`start_time_usec` | Auto-detect + all universal features + optional per-game adapter |
| **Steam macOS Library** | `steamapps` ACF manifest parsing + child executable PID resolution | Library discovery + universal monitoring + Session Readiness |
| **Wine / CrossOver / Whisky** | Bottle/prefix inspection + `wine64-preloader`/`wineserver`/D3DMetal/GPTK child matching | Multi-layer runtime tagging + universal monitoring + thermal/power/memory tracking |
| **Emulators** *(Dolphin, RPCS3, Ryujinx, PCSX2, RetroArch, etc.)* | Emulator bundle + active guest session attachment | Universal monitoring, frame-time log import, thermal/power alerts |
| **Manual Selection (Any Game / Binary)** | User selects running app/window/PID or executable bundle in UI | Full universal telemetry, Session Readiness, thermal carryover alert, manual session comparison |

### 2.2 Universal Capabilities (Always Available Without Game Adapters)
1. **Universal Hardware Telemetry (`OverdriveTelemetry` + `OverdrivePower`):**
   - System & per-core CPU utilization, attached target process CPU & `phys_footprint`/resident memory (`libproc` PID-reuse safe), unified memory VM/swap/pressure (`normal`/`warn`/`critical`), `thermal.state`, `power.low_power_mode`.
   - Capability-gated filtered `IOReport` CPU+GPU hardware power (`Mac17,2` / Build `25G332` cross-validated in `E3-01`; honest `unavailable` state on unverified chips/OS builds).
2. **Evidence-Based Session Readiness Advisor (`SessionReadinessAdvisor`):**
   - Pre-launch and live read-only checks grounded in `E3-02`/`E3-03`: AC power status, Low Power Mode, `thermal.state` (`nominal` vs `fair` thermal carryover warning vs `serious`/`critical` throttle alert), unified memory pressure & active swap, and sustained non-game CPU contention (> threshold advisory, leaving user control untouched).
3. **Noise-Floor-Aware Comparison Engine:**
   - Separates rendered vs frame-generated presentation metrics whenever available, never equates missing metadata to comparable configurations (`BenchmarkComparator`), and highlights minimum meaningful effect sizes (`CV%` / `2*CV%`, as established in `E3-02`: `0.445%` mean FPS, `5.625%` 1% low on tested baseline).
4. **Generic Benchmark Log Importer:** Accepts standard frame-time CSVs/logs with strict validation (`StrictCSVParser` / `BenchmarkStatistics`).

### 2.3 Extensible Game-Specific Adapters (`GameAdapter` Protocol)
- Adapters (`Cyberpunk2077Adapter` initially, cleanly extensible for future titles) opt into:
  - Safe read-only configuration snapshotting & canonical diffing (`UserSettings.json`, reversible backup/restore ONLY with explicit user confirmation).
  - Native built-in benchmark parsing (`frames.csv`, `summary.json`, verified `frameGenerationType` + FG timing column accounting).
  - Engine-verified optimization insights (e.g., `E3-06` empirical rule: warn users that Cyberpunk's in-game FPS clamp constrains **rendered** base frames rather than FSR3-generated output frames).

---

## 3. Phase 4 -> Phase 7 Execution Checklist
1. **Phase 4 — Optimization Intelligence Engine (Swift):**
   - `OverdriveRuntimeDiscovery`: Native + Steam + CrossOver/Whisky/Wine + Emulator discovery + manual process picker model.
   - `OverdriveIntelligence`: `SessionReadinessAdvisor`, `GameAdapter` registry (`UniversalFallbackAdapter` + `Cyberpunk2077Adapter`), `ProfileAdvisor` (evidence-tagged insights + reversible config backup/diffing), and Swift unit tests.
2. **Phase 5 — Security & Integrity Audit:**
   - Audit all path canonicalization, `O_NOFOLLOW`/symlink checks, safe file-descriptor writes, entitlement boundaries, zero `Process()`/`/bin/sh` injection risks, safe JSON/CSV decoding limits, and privacy guarantees.
3. **Phase 6 — Native SwiftUI Application (`OVERDRIVE.app`):**
   - Implement clean native Apple Silicon desktop UI (`Dashboard`, `Readiness`, `Games` [with Manual Picker + Runtime badges], `Benchmarks`, `Comparisons`, `Profiles`, `Reports`), zero Terminal dependency, `Obsidian`/`Graphite`/`Electric Violet` visual hierarchy.
4. **Phase 7 — Standalone `.dmg` Installer Packaging:**
   - Universal/arm64 Release build inside `OVERDRIVE.app`, asset catalog & icon, drag-to-`/Applications` `.dmg` creation, offline verification on clean launch, checksum manifest.
