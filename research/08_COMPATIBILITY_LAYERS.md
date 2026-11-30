# 08 — Native vs. Translated Gaming on Apple Silicon

## 1. Execution & Translation Landscape (2025–2026)

| Layer / Runtime | Target | Maintenance Status (2026) | Translation Overhead & Bottlenecks | Diagnostics & Telemetry |
| :--- | :--- | :--- | :--- | :--- |
| **Native ARM64 macOS (`Metal` / `MetalFX`)** | Native macOS apps (e.g., `Cyberpunk2077.app`, `E05`) | Active (Apple / Game Studios) | Zero CPU/API translation overhead; native TBDR & MetalFX | Metal HUD (`MTL_HUD_ENABLED`), native `frames.csv` (`E07`) |
| **Rosetta 2 (x86_64 macOS → ARM64)** | Legacy Intel macOS games | Active (Apple) | ~15–25% CPU translation overhead; x86 memory-ordering emulation | Metal HUD (if Metal-backed) |
| **Game Porting Toolkit / D3DMetal** | Windows DX11 / DX12 → Metal (via Wine) | Active (Apple; integrated into CrossOver & Sikarugir) | Moderate CPU + shader translation overhead; initial shader-compile stutter; extra RAM for Wine + DXBC/DXIL→Metal | `MTL_HUD_ENABLED=1` (`OSLog` `metal-HUD:`) |
| **CrossOver (CodeWeavers)** | Commercial Wine + D3DMetal/DXVK/MoltenVK | Actively maintained (Commercial) | Best-integrated Wine prefix management | `MTL_HUD_ENABLED`, `DXVK_HUD` |
| **Sikarugir (formerly Kegworks / Wineskin)** | Open-source Wine wrapper + Gcenx engines + D3DMetal | **Actively maintained** (Open Source) | Granular per-wrapper toggles for D3DMetal, DXMT, DXVK | `MTL_HUD_ENABLED`, `DXVK_HUD` |
| **Whisky (`Whisky-App/Whisky`)** | Open-source Wine + GPTK GUI | **Original archived (April 2025)**; community forks (`@frankea/Whisky`) exist | Same Wine + D3DMetal overhead | `MTL_HUD_ENABLED` |
| **DXVK / MoltenVK** | DX9/10/11 → Vulkan → Metal | Active (Upstream DXVK & MoltenVK) | Double-translation (`DX → Vulkan → Metal`) adds CPU/descriptor overhead vs D3DMetal for DX11/12; good for DX9/10/Vulkan | `DXVK_HUD=fps,frametimes` |

---

## 2. Key Architectural Differences for OVERDRIVE
- **Process Identification:** Native games appear as clean `.app` bundles (`com.cdprojektred.cyberpunk`). Translated games run under `wine64-preloader` / `wine-preloader` with Windows `.exe` arguments, requiring command-line/argument inspection via `libproc` (`proc_pidargs`) to identify the actual game.
- **Memory Overhead:** Translated Windows games carry Wine server + D3DMetal/MoltenVK translation heaps on top of game assets, making **16 GB Unified Memory pressure** significantly tighter than in native ARM64 builds.
- **Config Locations:** Native games store configs in `~/Library/Application Support/` or `~/Library/Containers/<bundle>/`; Wine games store configs inside Wine prefixes (`drive_c/users/crossover/...`). OVERDRIVE's adapter interface must abstract both.
