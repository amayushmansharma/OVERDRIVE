# 01 — Target Hardware & Operating System Environment

All data in this document was collected directly from the target machine using read-only commands (`E01`, `E02`, `E03`, `E04`, `E09`, `E10`, `E12`). Serial numbers, hardware UUIDs, and usernames have been redacted.

---

## 1. Hardware & System Specifications

| Attribute | Verified Value | Source / Probe |
| :--- | :--- | :--- |
| **Model Name** | MacBook Pro (14-inch, M5) | `system_profiler`, `E07b` |
| **Model Identifier** | `Mac17,2` | `sysctl hw.model` |
| **Model Number** | `MDE14HN/A` | `system_profiler` |
| **SoC / Processor** | Apple M5 (`ARM64_T8142`, `hw.cpufamily: 0x1d5a87e8`) | `uname -a`, `system_profiler` |
| **CPU Core Topology** | 10 physical / 10 logical cores: **4 Super** (`perflevel0`) + **6 Efficiency** (`perflevel1`) | `sysctl hw.perflevel0/1`, `E01` |
| **CPU Cache Sizes** | Super (`perflevel0`): L1i 192 KB, L1d 128 KB, L2 16 MB (shared across 4 cores)<br>Efficiency (`perflevel1`): L1i 128 KB, L1d 64 KB, L2 6 MB (shared across 6 cores)<br>Cache line: 128 B, Page size: 16 KB (`16384` B) | `sysctl hw.perflevel0/1.*`, `E01` |
| **GPU** | Apple M5, **10 GPU cores**, Metal 4 (`supportsFamily(.metal4) == true`), Hardware Ray Tracing (`supportsRaytracing == true`) | `system_profiler`, `E09` |
| **Unified Memory** | **16 GB** (`17179869184` bytes); Metal `recommendedMaxWorkingSetSize` = `12713115648` bytes (**12,124 MB**) | `sysctl hw.memsize`, `E09` |
| **Display** | Built-in Liquid Retina XDR Display: `3024 × 1964` native pixels (`1512 × 982` logical), ProMotion up to **120.0 Hz** (supported rates: 47.95, 48.0, 50.0, 59.94, 60.0, 120.0 Hz) | `system_profiler`, `E09` |
| **macOS Version** | **macOS 26.7.2** (Build `25G332`) | `sw_vers` |
| **Kernel Version** | Darwin Kernel Version `25.6.0` (`xnu-12377.161.15.701.48~2/RELEASE_ARM64_T8142 arm64`) | `uname -a` |

---

## 2. Available Developer Tools & Telemetry Utilities

Verified via `E01` and `E12`:
- **Active Developer Directory:** `/Library/Developer/CommandLineTools` (Full Xcode is **not** installed; `xctrace` fails with `tool 'xctrace' requires Xcode`).
- **Swift:** Apple Swift `6.3.3` (`arm64-apple-macosx26.0`).
- **Clang:** Apple clang `21.0.0` (`arm64-apple-darwin25.6.0`).
- **Python:** `3.12.16`.
- **Installed CLI Utilities:** `/usr/bin/powermetrics`, `/usr/bin/sample`, `/usr/sbin/spindump`, `/usr/sbin/ioreg`, `/usr/sbin/sysctl`, `/usr/bin/vm_stat`, `/usr/bin/memory_pressure`, `/usr/bin/pmset`, `/usr/sbin/taskpolicy`, `/usr/bin/nice`, `/usr/bin/renice`, `/usr/bin/top`, `/bin/ps`, `/usr/bin/fs_usage`, `/usr/sbin/iostat`, `/bin/launchctl`.

---

## 3. System Security Posture

Verified via `E01`:
- **System Integrity Protection (SIP):** `enabled` (`csrutil status`).
- **Gatekeeper:** `assessments enabled` (`spctl --status`).
- **Activation Lock:** `Enabled` (`system_profiler`).

---

## 4. Installed Gaming Software (Read-Only Discovery)

Verified via `E02`, `E05`, `E06`:
- `/Applications/Cyberpunk2077.app` (Version `2.3.3`, Bundle ID `com.cdprojektred.cyberpunk`, Mac App Store receipt `_MASReceipt`, native `arm64` Mach-O).
- `/Applications/Steam.app`.
- **No Wine/CrossOver/Whisky/Sikarugir installations** are currently present on the target machine.
