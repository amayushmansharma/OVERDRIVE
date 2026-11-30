# OVERDRIVE Phase 3 — Automated Test Results (Milestones 3.0 & 3.1)

## 1. Native Swift Engine Tests (`./scripts/run_tests.sh debug` & `release`)
Executed after Milestone 3.0 source edits (`OD-P3-01` through `OD-P3-06`) and pre-`E3-02` strict `frameGenerationType` + CSV FG-column guard updates.

- **Debug Suite Result (`./scripts/run_tests.sh debug`):** **45 tests in 6 suites passed** in `0.340 seconds` (including FSR3 Frame Generation 2:1, disabled 1:1, missing `frameGenerationType` rejection, missing CSV FG timing column rejection, unexpected ratios, corrupted FG tokens, real `r2` 3060/6120 reproduction, and historical 3163-frame preservation).
- **Release Suite Result (`./scripts/run_tests.sh release`):** **45 tests in 6 suites passed** in `0.350 seconds` (0 failures).

### Suite Breakdown & Key Regression Coverage
| Suite | Notable New / Verified Tests | Outcome |
| :--- | :--- | :--- |
| `OverdriveCoreTests` | `CapabilityRegistry` OS build (`25G332`) & safe error exit codes, `SafeJSON` finite enforcement, `UnitConverter` overflow bounds. | PASS |
| `OverdriveTelemetryTests` | `processSubqueryStatusSemantics` (`OD-P3-02` partial `taskinfo` vs valid `0`), same-second `startTimeUsec` PID reuse (`OD-P3-03`), `OD-P2-04` `libproc` vs `getrusage` accuracy, live host sampling. | PASS |
| `OverdriveGamesTests` | Exact bundle match, false-positive name rejection, same-second microsecond `startTimeUsec` PID reuse flagging (`OD-P3-03`). | PASS |
| `OverdrivePowerTests` | Channel signature validation (`OD-P3-06`), OS build mismatch downgrade (`25G999`, `OD-P3-05`), live filtered 2-channel native `IOReport` lifecycle (`CPU Energy` + `GPU Energy`), non-double-counting math. | PASS |
| `OverdriveBenchmarkTests` | `CyberpunkConfigSnapshot` canonical hashing (`OD-P3-01`), strict FSR3 FG `frameGenerationType == 1` + `'FSR3 Frame Generation (ms)'` column verification, comparator diff rejection, live read-only `UserSettings.json` capture, real `r2` & historical benchmark reproduction. | PASS |
| `OverdriveCLITests` | Deterministic real-process `SIGINT` handling exit code `130` (`OD-P3-04`), `doctor` JSON `os_build` verification, `capabilities`, `telemetry` JSONL integration. | PASS |

## 2. Phase 3 Experiment Harness & Analyzer Regression Tests
Executed after `E3-02` `thermal.state` schema remediation, real recorded Swift JSONL testing, crash-safe recovery/resume support, and final-trial cooldown removal:
- **`python3 -B phase-3/harness/tests/test_experiment_harness.py`:** **12 / 12 tests passed** (`OK`), covering state machine transitions, symlink rejection, config canonical diffing, categorical `thermal.state` (`nominal`/`fair`/`serious`/`critical`), `memory.pressure.level`, `power.low_power_mode` parsing, real recorded `E3-02_r1` and `E3-01_r2` Swift JSONL alignment, direct vs trapezoidal methodology guard, existing trial directory rejection, updated artifacts in existing benchmark directory + stabilization, bounded `EINTR` retry + cooperative cancellation escape, collector readiness timeout & early PID exit, missing/non-executable CLI binary structured error diagnostics, crash-safe post-processing exception preservation, `--resume` skip/`_attemptN` slot planning, `effective_cooldown_for_slot` final-trial cooldown skip, offline trial recovery, `_summarize_window_power`, `analyze_e3_06_pilot` rendered-vs-presented limiter classification, campaign variation/CV%/invalid-trial preservation, Mann-Whitney U, bootstrap CIs, BH FDR, and Pareto frontier.
- **`python3 -B phase-3/scripts/tests/test_analyze_e3_01.py`:** **9 / 9 tests passed** (`OK`), covering floor-truncated `<date>` intersection + sensitivity bounds, 1-active-sample rejection with benchmark present, sustained GPU>5W rejection without benchmark, unequal CPU/GPU coverage isolation & rejection, missing/duplicated intervals rejection, `>10ms` self-overlapping intervals rejection, invalid `L > U` timestamp anchor rejection, structured `BENCHMARK_PARSE_FAILED` CLI recovery without `CalledProcessError`, and mtime window / efficiency estimate classification on real `r2`.
