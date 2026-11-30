# 05 — Experimental Power Provider (Milestone 2.5)

**Status:** **Verified (Experimental / Opt-In Isolated)**  
**Raw Evidence:** `phase-2/evidence/power/telemetry_experimental_power_sample.jsonl`

## 1. Isolation & Ownership
- Disabled by default; `libIOReport.dylib` is dynamically loaded via `dlopen` in `NativeBridge.c` **only** when `--experimental-power` is passed (`otool -L` confirms zero hard-linked private libraries).
- `IOReportEnergyMath` extracts canonical non-overlapping domains (`CPU Energy` `mJ`, `GPU Energy` `nJ` or `GPU` `mJ`), rejecting `INT64_MIN`, negative values, duplicates, unknown units, and zero intervals.
- All CoreFoundation created/copied objects (`channels`, `subbed_channels`, `subscription`, `prev_sample`, `curr`, `delta`) are deterministically released via `CFRelease`.

## 2. Verification & Limitations
- `OverdrivePowerTests` (`4/4` tests, including live `NativeIOReportDataSource` create/sample/destroy lifecycle) pass.
- Output samples carry `availability: "experimental"` and `validation_status: "reference_cross_validated_at_idle"` on `Mac17,2`. Active gaming-load power remains uncalibrated.
