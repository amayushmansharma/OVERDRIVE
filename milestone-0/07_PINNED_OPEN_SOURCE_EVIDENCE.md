# 07 — Pinned Open-Source Evidence

**Raw Evidence:** `milestone-0/evidence/M0_oss_commits.txt`

| Repo & License | Pinned Commit Hash (Date) | Exact File & Line References | Technical Behavior & Relevance |
| :--- | :--- | :--- | :--- |
| **`vladkens/macmon`** (`MIT`) | `25e08b03f1796149262fcf521e70f52a9a0cf2b2` (`2026-11-30`) | `src/sources.rs` L168, L1335 (`IOReportCreateSubscription`), L1366 (`Energy Model`), L1529 (`IOHIDEventSystemClientCreate`), L1734 (`AppleSMC`)<br>`src/metrics.rs` L34, L60, L67 | Private `libIOReport`, `IOHID`, `AppleSMC`. **Critical finding at `src/metrics.rs` L34–67:** Documents that on macOS 27+, `Energy Model` counters can freeze to `0` and catch up in a single spike—reinforcing why OVERDRIVE must isolate `IOReport` behind an optional, spike-guarded provider. |
| **`exelban/stats`** (`MIT`) | `fa4235cd83f19f05d9369dd10c3d2ca8ab880fc6` (`2026-11-29`) | `Modules/Sensors/readers.swift` L39 (`IOReportCreateSubscription`), L547–551 (`Energy Model`)<br>`SMC/smc.swift` L172 (`IOServiceMatching("AppleSMC")`) | Public Mach + Private `IOReport`/`AppleSMC`/`IOHID`. Confirms Swift `IOReport` patterns; relies on community-maintained chip sensor tables. |
| **`tlkh/asitop`** (`MIT`) | `74ebe2cbc23d5b1eec874aebb1b9bacfe0e670cd` (`2023-01-24`) | `asitop/utils.py` L10–59 (`powermetrics` subprocess to `/tmp/asitop_powermetrics*`, `plistlib.loads`)<br>`asitop/parsers.py` L1–135 | Privileged `sudo powermetrics` CLI wrapper. Confirms `powermetrics` plist schema but requires root and subprocess spawning. |
