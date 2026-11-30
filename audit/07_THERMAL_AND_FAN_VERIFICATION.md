# 07 — Thermal State & Fan Monitoring Verification

## 1. System Thermal State (`ProcessInfo.thermalState`)
- **Verified (`E09`, `A01`):** Public Foundation API (`ProcessInfo.processInfo.thermalState`) returns `0` (`.nominal`), `1` (`.fair`), `2` (`.serious`), `3` (`.critical`) with zero privileges and zero overhead.
- **Sufficiency for Conservative Policy Engine:** **YES.** For a between-session or advisory engine, `.serious` / `.critical` transitions reliably indicate sustained thermal pressure without needing fragile per-chip SMC/IOHID diode maps.

## 2. Fan Presence & RPM Monitoring (`A-04`)
- **Chassis Type:** `Mac17,2` is a **14-inch MacBook Pro (M5)** (`E07b`), which has **active cooling** (unlike fanless MacBook Airs).
- **IORegistry Check (`A-04`):** `ioreg -r -c AppleSMC -l` returned **`0` fan-related lines** in the public IORegistry tree.
- **SMC Access:** Reading fan RPM (`FNum`, `F0Ac`) requires opening an undocumented `AppleSMC` IOKit UserClient (`IOConnectCallStructMethod`), which is private and hardware-dependent. Writing fan RPM requires `root` and risks interfering with Apple's thermal safety loop.
- **Verdict:** Mark Fan RPM as **UNSUPPORTED / EXCLUDED** in Phase 2 MVP. Never fabricate `0 RPM`, and never implement fan control.
