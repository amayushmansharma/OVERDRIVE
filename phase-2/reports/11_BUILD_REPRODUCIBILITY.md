# 11 — Build Reproducibility & Binary Verification (Milestone 2.8)

**Raw Evidence:** `phase-2/evidence/builds/release_binary_info.txt`

- **Toolchain:** Apple Swift `6.3.3` (`arm64-apple-macosx26.0`), macOS SDK `26.5` (CommandLineTools; no Xcode required for building).
- **Commands:**
  - `swift build` → `.build/debug/overdrive`
  - `swift build -c release` → `.build/release/overdrive` (`1.0 MB`, `Mach-O 64-bit executable arm64`)
  - `./scripts/run_tests.sh debug` & `./scripts/run_tests.sh release` (passes CommandLineTools `Testing.framework` & `lib_TestingInterop.dylib` rpaths).
- **Linked Libraries (`otool -L`):** `libSystem.B.dylib`, `AppKit`, `CoreFoundation`, `Foundation`, `libobjc.A.dylib`, and standard Swift runtime libraries. Zero third-party dylibs and zero hard-linked private frameworks (`libIOReport.dylib` is `dlopen`ed only when `--experimental-power` is passed).
- **Distribution Note:** Binary is local/ad-hoc built; Developer ID signing and Apple notarization are outside Phase 2 scope.
