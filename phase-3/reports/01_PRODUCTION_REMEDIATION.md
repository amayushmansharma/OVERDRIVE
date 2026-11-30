# OVERDRIVE Phase 3 — Milestone 3.0 Production Remediation Report

## Scope
Resolution of all 6 pre-Phase-3 review defects (`OD-P3-01` through `OD-P3-06`) identified prior to active-load gaming experiments. Every fix is implemented in native Swift 6 / C11 with zero external runtime dependencies.

## Defect Closure Summary

| ID | Component | Defect | Remediation | Verification |
| :--- | :--- | :--- | :--- | :--- |
| `OD-P3-01` | `OverdriveBenchmark` | No automated Cyberpunk `UserSettings.json` snapshot/hash verification; comparator could miss config drift outside `summary.json`. | Created `ConfigurationSnapshot.swift` (`CyberpunkConfigSnapshot`) using `O_NOFOLLOW` FD-based bounded reads, `StrictJSONParser`, CommonCrypto `CC_SHA256` (raw, canonical rendering, and full hashes), unknown-option preservation, and `BenchmarkComparator.compare(...)` pre/post mutation and cross-run diff enforcement. | Unit tests in `OverdriveBenchmarkTests` + live read-only `UserSettings.json` capture pass. |
| `OD-P3-02` | `OverdriveNativeBridge`, `OverdriveTelemetry` | Single boolean failure masked partial process subquery failures (`proc_pid_rusage` vs `proc_pidinfo(PROC_PIDTASKINFO)`) or conflated valid zero resident memory with failure. | Added `od_subquery_status_t` and independent `rusage_status`/`rusage_errno`, `taskinfo_status`/`taskinfo_errno`, `identity_status` across `NativeBridge.h/.c` and `ProcessTelemetry.swift`. | `processSubqueryStatusSemantics` in `OverdriveTelemetryTests` passes. |
| `OD-P3-03` | `OverdriveNativeBridge`, `OverdriveTelemetry`, `OverdriveGames` | Process baseline tracking checked whole-second `pbi_start_tvsec` only, missing sub-second PID reuse within 1 second. | Captured both `pbi_start_tvsec` and `pbi_start_tvusec` via `od_read_process_bsdinfo` and `od_read_process_metrics`; updated `ProcessCPUMath`, `TargetProcessIdentity`, `RunningProcessRecord`, and `GameDetector` (downgrading reused PIDs to `identity_uncertain`). | `processMulticoreAndPIDReuse` (`OverdriveTelemetryTests`) and `sameSecondMicrosecondPIDReuse` (`OverdriveGamesTests`) pass. |
| `OD-P3-04` | `OverdriveCLI` | Signal handling used `@unchecked Sendable` `TaskBox`, risking races on early `SIGINT`/`SIGTERM`. | Replaced `TaskBox` in `OverdriveEntrypoint.swift` with `OSAllocatedUnfairLock<EntrypointSignalState>` tracking `cancelledEarly` and `Task<Int32, Never>?`. | `realCLISIGINTCancellation` confirms clean exit code `130`. |
| `OD-P3-05` | `OverdriveCore`, `OverdrivePower`, `OverdriveCLI` | Idle `IOReport` validation guard checked OS version tuple without OS build (`kern.osversion`). | Added `osBuild` (`kern.osversion`) to `HostHardwareProfile` (`CapabilityRegistry.swift`), `doctor` text output (`CLICommands.swift`), and `ExperimentalPowerProvider` idle validation check (`25G332` required on `Mac17,2` / `26.7.2`). | `providerLifecycleAndFailure` verifies `25G999` downgrades to `experimental_unvalidated`. |
| `OD-P3-06` | `OverdriveNativeBridge`, `OverdrivePower` | `od_ioreport_create` subscribed to all 169 `Energy Model` channels (`0.6504%` 1-core CPU), causing excess overhead and undocumented channel sets. | Implemented two-pass pre-subscription filtering in `NativeBridge.c` (`CPU Energy` + canonical `GPU Energy` or fallback `GPU`), exporting `subscribed_channel_count`, `channel_signature`, and `providerVersion = "2.0.0-filtered"`. `IOReportEnergyMath.isExpectedChannelSignature` verifies signatures at runtime. | Live test verifies `<= 4` channels (observed `2` channels: `CPU Energy(mJ),GPU Energy(nJ)`). Sustained 120s CPU dropped from `0.6504%` to `0.4768%` (process rusage) / `0.3983%` (steady self-reported). |

## Constraints Preserved
- Zero `sudo` usage inside production binaries.
- Zero modifications to `UserSettings.json`, game bundles, or save data.
- `research/`, `audit/`, `milestone-0/`, and `phase-2/` directories preserved intact.
