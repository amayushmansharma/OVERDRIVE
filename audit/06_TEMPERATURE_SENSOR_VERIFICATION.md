# 06 — Temperature Sensor Verification

**Experiment ID:** `A-04` (`audit/probes/thermal_fan_probe.py` → `audit/evidence/A04_thermal_fan.txt`, SHA-256: `33e09e9278832f4338c8cef7f5bf00f117a37d8f6df728c342d83c594dbbda57`)  
**Exit Status:** `0`

## 1. Correction to Phase 1 (`E13`)
Phase 1 (`E13`) enumerated `143` **unfiltered** `IOHIDEventSystemClient` services and did not read actual values. When properly filtered (`PrimaryUsagePage = 0xFF00`, `PrimaryUsage = 5`, `kIOHIDEventTypeTemperature = 15`), `A-04` found **47** temperature services on Apple M5 (`Mac17,2`).

## 2. Observed Sensor Readings & Rejection of Invalid/Unidentified Values

| Sensor Identifier | Observed Value(s) | Unit | Interpretation & Validity | Production Decision |
| :--- | :--- | :--- | :--- | :--- |
| `PMU tdev1` | `-9201.14` | °C | **Invalid sentinel / broken reading** | **REJECT** |
| `PMU tcal`, `PMU2 tcal` | `51.82` (constant) | °C | **Calibration reference constant**, not a live die temp | **REJECT** |
| `SENSOR[23]` (`""`) | `event=NULL` | N/A | **Null event** | **REJECT** |
| `gas gauge battery` (multiple) | `28.00` – `28.70` | °C | Battery pack thermistor | **Plausible (Battery)**, non-public |
| `NAND CH0 temp` | `30.00` | °C | SSD NAND controller | **Plausible (Storage)**, non-public |
| `PMU tdie1..14`, `PMU2 tdie1..10` | `30.61` – `34.05` | °C | **Unidentified internal SoC die sensors** (cannot distinguish CPU vs. GPU vs. ANE on M5) | **REJECT for CPU/GPU °C** |
| `PMU tdev2..8`, `PMU2 tdev1..5` | `29.00` – `34.54` | °C | **Unidentified board/device sensors** | **REJECT** |

## 3. Verdict
- **Can actual M5 CPU/GPU die temperatures be reliably identified without private die maps?** **NO.**
- **Production Rule:** Exclude CPU/GPU °C from Phase 2 production telemetry. Use `ProcessInfo.thermalState` exclusively.
