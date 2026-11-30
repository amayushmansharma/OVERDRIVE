# OVERDRIVE Phase 3 — Experiment Orchestration & Statistical Infrastructure (Milestone 3.1)

## Architecture (`phase-3/harness/overdrive_experiment.py`)
The Phase 3 experimental harness separates orchestration, statistical testing, and artifact archival cleanly from the native Swift CLI (`Sources/`), invoking `.build/release/overdrive` over JSON/JSONL interfaces while preserving zero external Python dependencies (pure standard library).

### 1. Explicit Trial State Machine (`TrialState`)
Every trial records an immutable state transition log (`StateTransitionEvent` with UTC timestamps and explicit reason strings):
- Normal lifecycle: `REGISTERED` -> `AWAITING_APPROVAL` -> `PREFLIGHT` -> `READY` -> `COLLECTING` -> `VALIDATING` -> `COOLDOWN` -> `COMPLETE`
- Guarded exception/blocking outcomes: `INTERRUPTED`, `INVALIDATED`, `ABORTED`, `BLOCKED`
- Illegal transitions raise `ValueError` immediately.

### 2. Artifact Discovery & Non-Destructive Preservation
- `list_benchmark_dirs` + `discover_new_benchmark_dir` ensure unambiguous post-run discovery by requiring `len(after - before) == 1`.
- `preserve_raw_artifacts` copies `frames.csv`, `summary.json`, `UserSettings.json`, and telemetry logs into `phase-3/experiments/<ID>/trials/<trial_id>/raw/` with SHA-256 verification and strict no-overwrite / no-symlink guards. Game files under `~/Library/Containers/com.cdprojektred.cyberpunk/` are never edited or deleted.

### 3. Boundary Synchronization (`align_telemetry_to_window`)
- Aligns OVERDRIVE JSONL samples strictly by `monotonic_timestamp_ns` against benchmark launch/completion boundaries (`pre_count`, `during_count`, `post_count`, `coverage_fraction`).
- Checks `missed_deadlines_during`, `thermal_states_during`, and process identity continuity (`pid`, `start_time_sec`, `start_time_usec`) inside the measurement window.

### 4. Energy Integration & Calibration Gate
- `trapezoidal_energy_joules` integrates $\sum \frac{w_{i-1}+w_i}{2}(t_i - t_{i-1})$ over irregular or uniform intervals while rejecting non-monotonic timestamps or negative/non-finite power.
- `compute_energy_per_frame` refuses to emit `energy_per_frame_joules` unless `is_power_calibrated == True` AND `config_valid == True`.

### 5. Statistical & Pareto Analysis Engine
- Descriptive: Median, Q25, Q75, IQR, Min, Max, Mean.
- Inference: Two-sided tie-corrected **Mann-Whitney U** + Rank-Biserial Correlation effect size (explicitly flagging `underpowered=True` when $\min(n_x, n_y) < 4$).
- Uncertainty: Seeded deterministic **Bootstrap Percentile CI** (default 2000 resamples) for median differences and relative percentage shifts.
- Multiplicity Control: Monotonic step-up **Benjamini-Hochberg FDR** (`q`-values).
- Multi-Objective Selection: N-dimensional **Pareto Frontier** evaluator across maximization/minimization objectives (`avg_fps`, `one_pct_low`, `p99_frame_time_ms`, `watts`).

## Experiment Registry (`phase-3/EXPERIMENT_REGISTRY.json`)
Six experiment manifests (`E3-01` through `E3-06`) have been registered under `phase-3/experiments/<ID>/manifest.json`:
- `E3-01`: Active-Load Power Cross-Validation (`AWAITING_APPROVAL`, `requires_sudo=true`)
- `E3-02`: Telemetry Observer Effect Under Active 3D Load (`REGISTERED`)
- `E3-03`: Background Contention & Memory Pressure Impact Study (`REGISTERED`)
- `E3-04`: Configuration Sensitivity Matrix & Pareto Frontier (`REGISTERED`)
- `E3-05`: Thermal Soak & Back-to-Back Sustained Stability Characterization (`REGISTERED`)
- `E3-06`: Frame-Rate Cap & VSync Consistency / Efficiency Tradeoff (`REGISTERED`)
