# Sources & Verification Index

All local evidence files are stored in `OVERDRIVE/research/evidence/` (`E01`–`E13`) and probes in `OVERDRIVE/research/probes/`. Access date for all web sources and local probes: **2026-11-30**.

## 1. Local Read-Only Evidence (`Mac17,2`, macOS 26.7.2)
- `E01_devtools_security_sysctl.txt` — `xcode-select`, `swift`, `clang`, `python3`, CLI paths, `csrutil`, `spctl`, `sysctl hw.perflevel0/1`.
- `E02_installed_games_layers.txt` — `/Applications/Cyberpunk2077.app`, `/Applications/Steam.app`, absence of Wine/CrossOver/Whisky.
- `E03_cli_probes.txt` / `E03b_cli_probes.txt` — `pmset -g` (note: `memory_pressure -Q` blocked/timed out).
- `E04_ioreg_probes.txt` — `ioreg` dump of `AGXAccelerator`, `AppleSMC`, `IOReport` `Energy Model` channels (`GPU`, `PCPUDTL`, `ECPUDTL`, `DRAM`, etc.), `AppleSmartBattery`.
- `E05_cyberpunk_readonly.txt` — `Cyberpunk2077.app` `Info.plist` (`2.3.3`), `_MASReceipt`, `arm64` Mach-O, `otool -L` linked frameworks (`Metal`, `MetalFX`, `MetricKit`).
- `E06_cyberpunk_container_files.txt` — Container layout (`UserSettings.json`, `cache/ccs_cache`, `benchmarkResults/`).
- `E07_cyberpunk_benchmark_sample.txt` & `E07b_cyberpunk_summary.json` — `frames.csv` and `summary.json` schemas.
- `E08_cyberpunk_usersettings_summary.txt` — `UserSettings.json` (`version: 140`) groups and keys.
- `E09_swift_api_probe.txt` (`probes/probe_apis.swift`) — `ProcessInfo`, `MTLCreateSystemDefaultDevice()`, `CGDisplayCopyDisplayMode`, `proc_pidinfo`, `host_statistics64`, `libIOReport.dylib` symbol checks.
- `E10_power_vm_probes.txt` — `powermetrics` non-root denial, `vm_stat`, `sysctl vm.swapusage`, `kern.memorystatus_vm_pressure_level`.
- `E11_ioreport_probe.txt` — Non-root `IOReport` subscription & sampling (`Energy Model`, `CPU Stats`, `GPU Stats`).
- `E12_man_pages_probe.txt` — `taskpolicy`, `xctrace` (requires Xcode), `man powermetrics`.
- `E13_iohid_thermal_probe.txt` — `IOHIDEventSystemClient` symbol & service enumeration (`143` services non-root).

## 2. Authoritative External Sources
- **S-01:** `vladkens/macmon` (MIT, Rust) — Sudoless Apple Silicon `IOReport` monitoring. https://github.com/vladkens/macmon
- **S-02:** Apple Developer Documentation — `ProcessInfo.thermalState` & `isLowPowerModeEnabled`. https://developer.apple.com/documentation/foundation/processinfo/thermalstate
- **S-03:** macOS Manual Page — `powermetrics(1)` (local `man powermetrics`).
- **S-04:** Apple Developer Documentation — Hardened Runtime, SIP, and `Game Mode` on macOS. https://support.apple.com/en-us/105118
- **S-05:** Apple Developer Documentation — Monitoring graphics performance with Metal Performance HUD (`MTL_HUD_ENABLED`, `MTL_HUD_LOGGING_ENABLED`). https://developer.apple.com/documentation/xcode/monitoring-your-metal-apps-graphics-performance
- **S-06:** `exelban/stats` (MIT, Swift) — Apple Silicon `AppleSMC` / `IOHIDEventSystemClient` sensor patterns. https://github.com/exelban/stats
- **S-07:** `Whisky-App/Whisky` (GPL-3.0, Swift, Archived April 2025). https://github.com/Whisky-App/Whisky
- **S-08:** `Sikarugir` (Active macOS Wine/D3DMetal wrapper). https://sikarugir.com/
- **S-09:** `tlkh/asitop` (MIT, Python). https://github.com/tlkh/asitop
- **S-10:** `aristocratos/btop` (Apache 2.0, C++). https://github.com/aristocratos/btop
- **S-11:** `lavoiesl/osx-cpu-temp` (MIT, C — Intel SMC only). https://github.com/lavoiesl/osx-cpu-temp
- **S-12:** `flightlessmango/MangoHud` (MIT, C++ — Linux/Windows). https://github.com/flightlessmango/MangoHud
- **S-13:** `FeralInteractive/gamemode` (BSD-3-Clause, C — Linux). https://github.com/FeralInteractive/gamemode
- **S-14:** `GameTechDev/PresentMon` (MIT, C++ — Windows). https://github.com/GameTechDev/PresentMon
