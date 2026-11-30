# Power Provider Limitations, Security, Compatibility & Known Limitations

## Power Provider (`OverdrivePower`)
- **Opt-In Only:** Requires `--experimental-power`. Never initialized by default.
- **Private Interface:** Dynamically loads `/usr/lib/libIOReport.dylib`. Not an Apple-supported public API; subject to breakage or counter-freeze spikes (as documented in `vladkens/macmon` `25e08b03`).
- **Validation Scope:** Reference-cross-validated against `powermetrics` **only at idle** on `Mac17,2` (M5, macOS 26.7.2). Uncalibrated under active gaming loads.
- **Domain Purity:** Selects `CPU Energy` (never adds `ECPU + PCPU`) and `GPU Energy` (or `GPU` fallback; never adds both).

## Security & Privacy
- Requires **zero administrator privileges**, **zero security bypasses** (SIP & Gatekeeper remain enabled), **zero game file writes**, and **zero network activity**.
- Redacts/avoids usernames and unrelated command lines in telemetry snapshots.

## Platform Compatibility & Known Limitations
- **Tested Hardware:** `Mac17,2` (14-inch MacBook Pro, Apple M5, 16 GB, macOS 26.7.2 `25G332`). Other Apple Silicon Macs are architecturally supported (`arm64` macOS 14+) but untested; Intel Macs are unsupported.
- **Excluded Metrics:** Live FPS, live individual frame times, CPU/GPU °C, CPU/GPU MHz, Fan RPM, and game config writes (`UserSettings.json`) are intentionally excluded in Phase 2.
- **Building/Testing Without Full Xcode:** On macOS Command Line Tools without Xcode, `swift test` requires `scripts/run_tests.sh` to pass the CommandLineTools `Testing.framework` and `lib_TestingInterop.dylib` rpaths.
