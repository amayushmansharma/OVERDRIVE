# 09 — Production Code Self-Audit & External Remediation Log (Milestone 2.8)

> [!NOTE]
> **Self-Audit Disclosure:** Initial code review was performed by the implementing agent; additional defects (`OD-P2-05` through `OD-P2-12`) were identified by an external review and remediated with regression tests.

## 1. Remediated Defect Register
- `OD-P2-01` (Deprecation Warning): `String(cString:)` in `CapabilityRegistry.swift` → fixed to `String(decoding: ..., as: UTF8.self)`.
- `OD-P2-02` (CSV BOM Bug): `StrictCSVParser.parse` failed on `\u{FEFF}` prefix in Swift `String` → fixed & tested.
- `OD-P2-03` (CLI Testability): Replaced `main.swift` with `@main struct OverdriveEntrypoint`.
- `OD-P2-04` (Critical Timebase Bug): `proc_pid_rusage` `ri_user_time`/`ri_system_time` on ARM64 return Mach absolute ticks (`125/3` ns/tick), not nanoseconds → fixed in `NativeBridge.c` via `mach_timebase_info` + `getrusage` regression test.
- `OD-P2-05` (`BenchmarkComparator.swift`): Equal `nil` metadata no longer classifies runs as `.comparable`; now checks `gameVersion`, `macProductName`, `osVersion`, `renderWidth`, `renderHeight`, `presetName`, `mfxEnabled`, `fsr3FrameGenEnabled`, `drsEnabled`, `fpsClamp` and downgrades missing metadata to `.descriptiveOnly`.
- `OD-P2-06` (`BenchmarkStatistics.swift`): Duration tolerance now sums per-token half-ULP decimal precision rather than extrapolating `maxDecimals` across the dataset; scientific notation (`e`/`E`) explicitly rejected; `0.0001 s` IEEE-754 float accumulation margin documented.
- `OD-P2-07` (`FileStabilityChecker.swift` & `BenchmarkStatistics.swift`): Converted to `open(O_RDONLY | O_NOFOLLOW)`, `fstat`, bounded `read()`, post-read `fstat`/`lstat`, and post-analysis revalidation of both artifacts before returning `.completeVerified`.
- `OD-P2-08` (`SamplingCoordinator.swift`): External `--pid` metrics now emit under `target_process.*` (never `self.*`) with explicit `TargetProcessIdentity`.
- `OD-P2-09` (`SamplingCoordinator.swift`): `ProviderStatus` now reflects `"ok"`, `"warming_up"`, `"partial"`, or `"failed"` from actual metric availability.
- `OD-P2-10` (`IOReportPowerProvider.swift`): `.referenceCrossValidatedAtIdle` restricted strictly to `Mac17,2` **and** `macOS 26.7.2`.
- `OD-P2-11` (`OverdriveBenchmarkTests.swift`): Replaced silent `return` on missing historical fixture with explicit `.enabled(if:)` test trait.
- `OD-P2-12` (`measure_sustained_overhead.py`): Removed user-specific paths, added strict exit code & sample count validation (`COMPLETE` vs `INCOMPLETE_OR_FAILED`), and preserved raw JSONL evidence.
