# 05 — FPS Measurement Investigation

## 1. Core Technical Reality on macOS
Unlike Windows—where tools like RivaTuner Statistics Server (RTSS) and PresentMon hook DXGI/D3D11/D3D12/Vulkan swapchains or consume ETW (Event Tracing for Windows) `DxgKrnl` present events—**macOS provides NO public, system-wide ETW-equivalent API for an unprivileged third-party app to read another process's rendered frame timestamps.**

### Why External Injection/Hooking Fails on Modern macOS
- **Hardened Runtime & Library Validation:** Modern macOS games (including Mac App Store titles like `Cyberpunk2077.app`, `E05`) are signed with Hardened Runtime / App Sandbox, which blocks `DYLD_INSERT_LIBRARIES` dylib injection unless SIP is disabled or the binary is re-signed.
- **Task Port Restrictions:** `task_for_pid()` is blocked by SIP for third-party apps, preventing external memory reading of swapchain structures.
- **Why Display Refresh Rate & Screen Capture Are Invalid Substitutes:**
  - `CGDisplayCopyDisplayMode` reports `120.0 Hz` (`E09`), which is the panel's ProMotion ceiling, not the game's render rate.
  - `ScreenCaptureKit` / `CGDisplayStream` captures compositor (`WindowServer`) output, which is quantized to VSync/ProMotion intervals, drops/duplicates frames under compositor load, and adds capture overhead—making it **unsuitable for 1% low FPS or frame-time variance**.

---

## 2. Viable, Non-Invasive FPS & Frame-Time Sources on macOS

1. **Metal Performance HUD Logging (`MTL_HUD_ENABLED=1` + `MTL_HUD_LOGGING_ENABLED=1`):**
   - **Mechanism:** Built directly into Apple's `Metal.framework`. When enabled via environment variables at process launch (or `launchctl setenv` / `Shift + F8` toggle), Metal emits `metal-HUD:` lines roughly once per second into the **macOS Unified Logging System (`OSLog`)**, containing frame numbers, missed/dropped frames, frame present intervals, GPU times (ms), and memory stats.
   - **Pros:** Zero code injection, zero SIP modification, works for both native Metal games and D3DMetal/MoltenVK translated games.
   - **Cons / Open Verification:** Logs are 1-second aggregates (not raw per-frame microsecond lists for true 0.1% lows), and **Mac App Store sandboxed apps (`Cyberpunk2077.app`) may strip/ignore `--env` flags** depending on LaunchServices sandboxing (must be verified in Phase 2).
2. **Game-Native Benchmark Outputs (Highest Accuracy):**
   - **Example (`Cyberpunk2077.app`, `E07`):** The built-in benchmark writes `frames.csv` (exact per-frame `Frame index`, `Frame time (ms)`, `FSR3 Frame Generation (ms)`, `CPU memory (MB)`, `GPU memory (MB)`) and `summary.json` (`averageFps`, `minFps`, `maxFps`, `frameNumber`, `time`).
   - **Pros:** Exact ground-truth frame times enabling true Median, 1% Low, 0.1% Low, and stutter analysis.
   - **Cons:** Only available during benchmark runs, not arbitrary live gameplay.
3. **Compatibility-Layer HUDs (Translated Windows Games):**
   - **DXVK:** Supports `DXVK_HUD=fps,frametimes` and `DXVK_LOG_PATH` / frame-time CSV logging when configured at Wine launch.
   - **D3DMetal:** Uses Apple's Metal Performance HUD (`MTL_HUD_ENABLED=1`).
4. **Instruments / Metal System Trace (`xctrace`):**
   - Requires full Xcode (`E12` verified `xctrace` fails with Command Line Tools alone) and imposes high trace overhead; unsuitable for lightweight background gaming telemetry.

---

## 3. Direct Answers to Key Questions

| Question | Answer |
| :--- | :--- |
| **Can an ordinary macOS app measure actual FPS of an arbitrary game?** | **No.** Not universally without launch-time Metal HUD opt-in or game-native output. |
| **Can it collect accurate individual frame times?** | **Only** from game-native exports (`frames.csv`), DXVK logs, or developer tracing—not externally from arbitrary apps. |
| **Can it distinguish game FPS from display refresh rate?** | **Yes** when using `metal-HUD:` logs or `frames.csv`; **No** if using `ScreenCaptureKit` or `CGDisplay`. |
| **Can it calculate reliable 1% lows?** | **Yes** from `frames.csv` (per-frame data); **No** from 1 Hz `metal-HUD:` summaries. |
| **Can it monitor games without injecting code?** | **Yes**, via `MTL_HUD_LOGGING_ENABLED=1` (`OSLog`) or parsing game benchmark files. |
| **Can it support fullscreen games & translated Windows games?** | **Yes**—both `MTL_HUD_LOGGING_ENABLED=1` and `DXVK_HUD` work in fullscreen and translated pipelines (subject to Mac App Store env-var caveat). |
