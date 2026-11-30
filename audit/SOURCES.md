# Audit Sources & Evidence Integrity Index

## 1. Local Audit Evidence (`OVERDRIVE/audit/evidence/`, 2026-11-30)
SHA-256 checksums recorded in `audit/evidence/SHA256SUMS.txt`:
- `A01_hardware_baseline.txt` (`bbb6b603...`) — `sw_vers`, `uname -a`, `sysctl`, `csrutil`, `spctl`, `swift --version`, `xcrun --show-sdk-version`.
- `A02_cpu_mem_overhead.txt` (`71f1ae90...`) — `probes/cpu_mem_overhead_probe.swift` (`host_statistics64`, `host_processor_info`, `host_page_size`, `proc_pid_rusage`, 250ms/500ms/1000ms overhead).
- `A02b_vm_stat_ref.txt` (`7b6502bd...`) — `vm_stat`, `sysctl vm.swapusage`, `kern.memorystatus_vm_pressure_level`.
- `A03_ioreport_channels.txt` (`91314b1b...`) — `probes/ioreport_deep_probe.py` (`Energy Model`, `CPU Stats`, `GPU Stats` channels, units, and 1s deltas).
- `A04_thermal_fan.txt` (`33e09e92...`) — `probes/thermal_fan_probe.py` (47 filtered `IOHID` temp sensors + `AppleSMC` `ioreg` fan check).
- `A05_cyberpunk_bench_crossval.txt` (`c1b21256...`) — `probes/cyberpunk_bench_parser.py` cross-validation on `benchmark_2026-11-15_15-09-42`.
- `A06_bench_parser_tests.txt` (`110ea617...`) — `tests/test_bench_parser.py` (10/10 synthetic unit tests passing).
- `A07_game_detection.txt` (`639e6bdd...`) — `probes/game_detection_probe.swift` (`NSWorkspace` + `libproc`).

## 2. External References
- `vladkens/macmon` (MIT): https://github.com/vladkens/macmon
- `exelban/stats` (MIT): https://github.com/exelban/stats
- `tlkh/asitop` (MIT): https://github.com/tlkh/asitop
- `Whisky-App/Whisky` (GPL-3.0, Archived): https://github.com/Whisky-App/Whisky
- Apple Developer Documentation — `ProcessInfo.thermalState`, `host_statistics64`, Metal Performance HUD (`MTL_HUD_ENABLED`, `MTL_HUD_LOGGING_ENABLED`).
