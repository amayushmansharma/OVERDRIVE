# 02 — Independent Hardware & Environment Verification

**Experiment ID:** `A-01` (`audit/evidence/A01_hardware_baseline.txt`, SHA-256: `bbb6b60322056c2503d25efa03ecf5a8604eacf705f4e5bdac5594ac42e2036e`)  
**Exit Status:** `0`

| Parameter | Independently Verified Value | Command Used |
| :--- | :--- | :--- |
| **Mac Model** | `Mac17,2` (MacBook Pro 14-inch, M5 — active cooling chassis, see `07_THERMAL_AND_FAN_VERIFICATION.md`) | `sysctl hw.model` |
| **Apple Silicon Generation** | Apple M5 (`ARM64_T8142`) | `uname -a` |
| **CPU Configuration** | 10 physical / 10 logical cores: **4 Super** (`perflevel0`) + **6 Efficiency** (`perflevel1`) | `sysctl hw.ncpu hw.perflevel0.* hw.perflevel1.*` |
| **Unified Memory** | 16 GB (`17179869184` bytes), `16384`-byte page size, `128`-byte cache line | `sysctl hw.memsize hw.pagesize hw.cachelinesize` |
| **macOS Version & Build** | macOS `26.7.2` (Build `25G332`) | `sw_vers` |
| **Kernel Version** | `Darwin Kernel Version 25.6.0` (`RELEASE_ARM64_T8142 arm64`) | `uname -a` |
| **Developer Tools & SDK** | `/Library/Developer/CommandLineTools`, Swift `6.3.3` (`arm64-apple-macosx26.0`), macOS SDK `26.5` (`/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk`) | `xcode-select -p`, `swift --version`, `xcrun --show-sdk-version` |
| **Security Restrictions** | SIP: `enabled`; Gatekeeper: `assessments enabled` | `csrutil status`, `spctl --status` |

**Verdict:** **VERIFIED.** All hardware and OS baseline facts from Phase 1 are independently confirmed.
