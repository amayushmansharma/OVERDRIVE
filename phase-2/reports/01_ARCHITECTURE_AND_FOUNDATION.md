# 01 — Architecture & Foundation (Milestone 2.1)

**Status:** **Verified**  
**Swift Toolchain:** Apple Swift `6.3.3` (`arm64-apple-macosx26.0`), macOS SDK `26.5` (CommandLineTools), deployment target `.macOS(.v14)`.

## 1. Package & Module Design
- `Package.swift` uses Swift 6 language mode (`swiftLanguageMode(.v6)`) with strict concurrency and **zero third-party dependencies**.
- **Modules:**
  - `OverdriveNativeBridge` (C): Safe Mach/sysctl/libproc wrappers + isolated optional `dlopen(libIOReport)` context.
  - `OverdriveCore`: `OverdriveError`, `OverdriveClock` (`CLOCK_UPTIME_RAW`), `MetricSample`, `MetricUnit`, `MetricAvailability`, `ValidationStatus`, `UnitConverter`, `SafeJSON`, `CapabilityRegistry`.
  - `OverdriveTelemetry`, `OverdriveGames`, `OverdriveBenchmark`, `OverdrivePower`, `OverdriveCLI`.

## 2. Build & Test Verification
- `swift build` and `swift build -c release` pass with zero warnings after fixing `String(cString:)` deprecation in `CapabilityRegistry.swift`.
- `OverdriveCoreTests` (`5/5` tests) pass via `./scripts/run_tests.sh`, verifying `value: null` JSON encoding, non-finite rejection, overflow checks, and default exclusion of private/unsupported capabilities.
