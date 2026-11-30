# 10 — Revised Phase 2 Engineering Contract

## 1. Scope & CLI Surface
A **native ARM64 headless Swift 6 CLI** (`SwiftPM`, zero third-party dependencies in MVP) exposing:
```text
overdrive doctor         # Runtime environment, security, & capability self-check
overdrive capabilities   # JSON/human report of available vs. unavailable providers
overdrive telemetry      # 1 Hz public Mach/libproc/ProcessInfo sampler (+ optional IOReport)
overdrive games detect   # NSWorkspace + libproc game process detector
overdrive bench parse    # Strict Cyberpunk benchmark parser (v2 spec)
overdrive bench compare  # A/B comparison across benchmark runs (with statistical & category tags)
```

## 2. Mandatory Design Properties
- **Unit-Aware Metric Representation:** Every metric carries `{ value, unit, availability, source, timestamp_monotonic_ns, interval_s, validation_status, failure_reason }`. Unavailable metrics emit `null` / `UNAVAILABLE` (never `0` or estimates).
- **Private Interface Isolation (`IOReport`):** Isolated behind an optional `PowerTelemetryProvider` protocol; dynamically loaded via `dlopen`, disabled by default unless `--experimental-power` (or validated), fails closed on `INT64_MIN` / unsupported units / macOS 27+ spike anomalies.
- **Live FPS Isolation:** Excluded from Phase 2 MVP (`A-09` inconclusive). Only post-benchmark `frames.csv` + `summary.json` parsing is included.
- **Benchmark Parser Spec:** Must reproduce `cyberpunk_bench_parser_v2.py` behavior (strict `0..N-1` continuity, strict CSV/JSON validation rejecting `bool`/`NaN`/`Inf`/duplicate keys, cumulative rounding tolerance, distinct `game_reported_min/max_fps` vs raw reciprocals).
- **Resource & Ownership Targets:** `1 Hz` default, `<0.5%` of 1 core CPU, `<10 MB` `phys_footprint`, mandatory `vm_deallocate` and `CFRelease`.

## 3. Explicit Phase 2 Exclusions
GUI / SwiftUI dashboard, automatic game optimization, **any** game config writes (`UserSettings.json`), fan control, CPU/GPU overclocking, RAM/cache purging, security bypasses, universal live FPS, CPU/GPU °C, Fan RPM, CPU/GPU MHz.
