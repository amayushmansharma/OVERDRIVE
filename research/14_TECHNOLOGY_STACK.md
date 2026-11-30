# 14 — Technology Stack Evaluation

## 1. Language & Framework Comparison

| Technology | Hardware API Access | Overhead & Footprint | Native Interop | Build & Distribution | Testing | Verdict |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Swift (6.3+)** | Direct interop with Foundation (`ProcessInfo`), Metal, CoreGraphics, `OSLog`, `NSWorkspace`, and C Darwin/Mach/`IOReport` | Very low (~5–15 MB RSS, <0.5% CPU for 1 Hz sampler) | **First-class** (zero FFI boilerplate for Apple frameworks) | Built into macOS Command Line Tools (`swift build`, `E01`); single universal/arm64 Mach-O binary | `swift test` (XCTest / Swift Testing) | **Recommended Core Language** |
| **C (bridging module)** | Direct headers for `libproc`, `mach/host_info.h`, `sys/sysctl.h`, `dlopen(libIOReport)` | Minimal | Seamless via SwiftPM C-target | Built into Clang 21 (`E01`) | Unit tested via Swift | **Recommended Thin C-Shim** (for `IOReport` CF types) |
| **Rust** | Good for Mach/sysctl/`IOReport` (proven by `macmon`), awkward for `AppKit`/`OSLog`/`Metal` Objective-C bridging | Very low | Requires `objc2` / `core-foundation` crates | Extra toolchain (`rustup`/`cargo`) not installed by default (`E01`) | `cargo test` | **Rejected** (unnecessary complexity vs Swift for macOS-only app) |
| **C++** | Good Mach/IOKit, verbose for Foundation/`OSLog`/`NSWorkspace` | Very low | Manual ObjC++ bridging | Higher memory-safety risk | Catch2/GTest | **Rejected** |
| **Python 3** | Requires `ctypes` for Mach/`IOReport`; high interpreter overhead (~30+ MB) | Moderate | Slow FFI | Hard to notarize/distribute cleanly | `pytest` | **Research Probes Only** (never production) |
| **SQLite (via `libsqlite3` built into macOS)** | N/A (storage) | Negligible | System `/usr/lib/libsqlite3.dylib` (zero external deps) | Zero dependency bloat | SQLite in-memory tests | **Recommended** for benchmark run storage (or JSON/CSV in Phase 2 MVP) |

## 2. Recommended Minimal Production Stack
- **Core Engine & CLI:** **Swift 6** (Swift Package Manager) + a minimal **C bridging target** for `libIOReport` dynamic symbol loading (`dlopen`) and `libproc` structs.
- **Storage:** Structured **JSON/CSV** exports per benchmark run in Phase 2 (zero external DB dependencies; optional system `libsqlite3` later if multi-run querying grows).
- **UI:** **None in Phase 2** (Headless CLI first; optional SwiftUI menu bar in Phase 3+).
- **External Dependencies:** **Zero third-party packages** in Phase 2 MVP (or at most `swift-argument-parser` if desired, though even simple subcommand routing is trivial).
