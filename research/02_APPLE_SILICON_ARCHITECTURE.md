# 02 — Apple Silicon Architecture & Gaming Implications

## 1. CPU Architecture (Apple M5 — `T8142`)

### Topology & Cache Hierarchy
On the target Apple M5 (`Mac17,2`), `sysctl` (`E01`) confirms an asymmetric heterogeneous multi-processing (HMP) layout:
- **Performance ("Super") Cluster (`perflevel0`):** 4 physical cores sharing a **16 MB L2 cache**, with 192 KB L1i and 128 KB L1d per core.
- **Efficiency Cluster (`perflevel1`):** 6 physical cores sharing a **6 MB L2 cache**, with 128 KB L1i and 64 KB L1d per core.
- **Page & Cache Line Geometry:** 16 KB (`16384` B) VM pages, 128-byte cache lines.

### Thread Scheduling, QoS, and Control Limits
- **XNU Scheduler & QoS:** macOS uses the XNU Mach thread scheduler driven by **Quality of Service (QoS)** classes (`userInteractive`, `userInitiated`, `default`, `utility`, `background`) via `pthread_attr_set_qos_class_np` / Grand Central Dispatch (`DispatchQoS`).
- **Core Assignment Reality:** Apple Silicon **does not expose public CPU affinity / core-pinning APIs** (`sched_setaffinity` does not exist on macOS; `THREAD_AFFINITY_POLICY` is only a cache-sharing hint and is largely ignored for P/E core placement on Apple Silicon). The XNU scheduler + Closed-Loop Performance Controller (CLPC) dynamically decide whether a thread runs on Super or Efficiency cores and at what DVFS frequency.
- **Third-Party Influence on Another Process:** An unprivileged third-party app **cannot** directly alter another app's internal thread QoS classes. It can only:
  1. Influence **process-level** priority/throttling for its own or user-owned processes via `renice` (lowering priority / raising nice value `> 0` without root; raising priority `< 0` requires `root`) or `taskpolicy -b` (marking background processes as `PRIO_DARWIN_BG`, throttling them to Efficiency cores and lower I/O/CPU budgets).
  2. Rely on **macOS Game Mode** (automatic for full-screen games) to boost game thread priority and suppress background tasks.

---

## 2. GPU Architecture (Apple M5 10-Core GPU)

### Tile-Based Deferred Rendering (TBDR) & Metal 4
- **TBDR:** Unlike desktop immediate-mode GPUs, Apple GPUs divide render targets into tiles processed in high-speed on-chip tile memory, drastically reducing DRAM bandwidth for depth/color blending.
- **Metal 4 & Hardware Ray Tracing:** Verified via `E09` (`supportsFamily(.metal4) == true`, `supportsRaytracing == true`).
- **MetalFX Upscaling:** Spatial and temporal upscaling integrated into `MetalFX.framework` (linked by Cyberpunk 2077, `E05`).
- **Shader Compilation & Pipeline Caching:** Metal pipelines (`MTLRenderPipelineState`) compile to Apple GPU machine code. Games cache compiled binaries (e.g., Cyberpunk 2077's `cache/ccs_cache`, `E06`). Cold shader compilation causes CPU/GPU frame-time spikes ("shader stutter") that cannot be fixed externally—only mitigated by preserving valid shader caches.

### External Monitoring Accessibility
- `MTLCreateSystemDefaultDevice()` (`E09`) exposes **device-level static/global properties** (`name`, `hasUnifiedMemory`, `recommendedMaxWorkingSetSize` = `12,124 MB`, `supportsRaytracing`, `counterSets`).
- **Critical Limitation:** `dev.counterSets` on the target M5 only exposes `timestamp` (`E09`), and `dev.currentAllocatedSize` only reflects the **calling process's** Metal allocations—**not** another game's GPU memory or per-pass GPU execution time. Inspecting another process's Metal command queues or GPU counters requires Instruments / Xcode Metal System Trace (with developer entitlements/root), not an external user-space app.

---

## 3. Unified Memory Architecture (UMA)

- **Shared Pool:** CPU and GPU share the same 16 GB LPDDR5x/unified physical pool (`hasUnifiedMemory == true`). On this 16 GB M5 Mac, macOS sets Metal's `recommendedMaxWorkingSetSize` to **12,124 MB (~11.84 GB)** (`E09`), leaving ~4.16 GB for macOS kernel, WindowServer, and background services.
- **Memory Pressure, Compression & Swap:** `vm_stat` and `sysctl` (`E10`) show active `compressor_page_count` (`286,204` pages = ~4.47 GB occupied by compressor) and encrypted swap (`218.06 MB` used of `1024 MB`). When a game approaches ~12 GB GPU+CPU working set, macOS compresses inactive pages and swaps to NVMe SSD, causing asset-streaming stutter.
- **Why Reducing Unrelated Workloads Helps (Only Under Genuine Pressure):** Closing genuinely heavy background apps (e.g., Electron apps, browsers with dozens of tabs) frees physical pages, preventing game assets from being compressed or paged out.
- **Why Forcibly Clearing Caches (`purge`) Hurts Performance:** macOS uses free RAM as a **Unified Buffer Cache (file-backed pages)** (`191,249` file-backed pages in `E10`). Running `purge` evicts cached game assets and shared libraries, forcing expensive NVMe disk reads and decompression stalls during gameplay.

---

## 4. Thermal Architecture

- **Thermal Pressure vs. Actual Temperature:**
  - **Public API (`ProcessInfo.thermalState`):** Returns 4 coarse states (`nominal`, `fair`, `serious`, `critical`, `E09`). This is the **only** officially supported, stable, sandboxing-safe thermal signal.
  - **Actual Sensor Temperatures:** Exposed via private `IOHIDEventSystemClient` (`E13`) and `AppleSMC` keys, which change across Apple Silicon generations and are undocumented.
- **Sustained vs. Burst Performance:** The 14-inch MacBook Pro M5 has active cooling (fan), unlike fanless MacBook Airs, but sustained simultaneous CPU+GPU gaming loads (~25–35W+ SoC) will still raise die temperatures and trigger CLPC DVFS throttling if ambient temperature is high or vents are obstructed.
- **Fan Control:** macOS/SMC manages the fan curve automatically. Third-party fan overrides require privileged SMC writes (and are unnecessary/risky compared to reducing SoC heat generation at the source via frame-rate caps or upscaling).
