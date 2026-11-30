# OVERDRIVE Architecture

OVERDRIVE is a modular Swift 6 (`SwiftPM`) ARM64 macOS engine separated into reusable libraries consumed by a thin CLI (`OverdriveCLI`):

```text
OverdriveCLI (thin CLI, signal handling, JSON/JSONL/text formatting)
 ├── OverdriveCore        (MetricSample, MetricUnit, OverdriveClock, OverdriveError, CapabilityRegistry, SafeJSON)
 ├── OverdriveTelemetry   (Mach CPU/per-core, libproc process accounting, VM/swap/pressure, ProcessInfo thermal, SamplingCoordinator)
 ├── OverdriveGames       (NSWorkspace + libproc identity, GameRegistry for Cyberpunk 2077)
 ├── OverdriveBenchmark   (FileStabilityChecker, StrictCSVParser, StrictJSONParser, BenchmarkAnalyzer, BenchmarkComparator, BenchmarkDiscovery)
 ├── OverdrivePower       (Optional, disabled-by-default ExperimentalPowerProvider over dynamic IOReport)
 └── OverdriveNativeBridge (Thin C shim for Mach, libproc, sysctl, and optional dlopen(libIOReport.dylib))
```

- **Zero third-party dependencies** in Phase 2.
- **No GUI / No background daemon / No config writes** in Phase 2.
- **Private API isolation:** `libIOReport.dylib` is never loaded unless `--experimental-power` is explicitly passed.
