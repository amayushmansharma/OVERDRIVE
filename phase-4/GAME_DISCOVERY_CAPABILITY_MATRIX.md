# Universal Game Discovery & Capability Matrix

**Implementation:** `Sources/OverdriveGames/Universal/UniversalGameModels.swift`, `UniversalDiscoveryEnvironment.swift`, `UniversalGameDiscoveryService.swift`.

## 1. Bounded Discovery Sources (Zero Full-Disk Crawl / No Full Disk Access)
`MacOSUniversalDiscoverySource` reads only explicit, shallow macOS locations plus live `NSWorkspace.shared.runningApplications` and `od_list_all_pids` (`max 4096 PIDs`):
1. **Verified Registry (`GameRegistry.verifiedGames`):** Exact bundle ID lookup (`NSWorkspace.shared.urlForApplication(withBundleIdentifier:)`).
2. **Steam Libraries:** `~/Library/Application Support/Steam/steamapps/libraryfolders.vdf` parsed strictly by `ValveVDFParser`, followed by `appmanifest_<appid>.acf` inspection in each discovered `steamapps/` directory (excluding internal Steamworks/Proton/runtime tool entries).
3. **Translation Layers (`CrossOver`, `Whisky`, `Wine`):** Inspects known wrapper bundle IDs (`com.codeweavers.CrossOver`, `com.isaacmarovitz.Whisky`), shallow bottle directories (`CrossOver/Bottles`, `Whisky/Bottles`), and running Wine binaries (`wine`, `wine64`, `wine-preloader`, `wine64-preloader`, `wineserver`, `wineloader`). Marks wrapper sessions `.identityUncertain` (`runtimeIntegrationVerified: false`) unless a specific guest game is manually attributed.
4. **Emulators:** Known descriptors in `KnownRuntimeCatalog` (`PCSX2`, `RPCS3`, `Dolphin`, `Ryujinx`, `RetroArch`) flagged `.identityUncertain` when active so host emulator execution is never confused with specific ROM/title telemetry.
5. **Mac App Store Bundles:** Shallow directory inspection of `/Applications` and `~/Applications` checking `Contents/_MASReceipt/receipt` and `Info.plist` `LSApplicationCategoryType`. Non-game MAS apps (e.g., productivity/chat tools declaring non-game categories) are automatically excluded from auto-discovery while keeping game categories (`*games*`) eligible.
6. **Manual User Library Actions:** `registerApplicationBundle(at:customName:)`, `registerRunningProcess(_:customName:)`, `renameCustomEntry(gameId:newName:)`, and `forgetCustomEntry(gameId:)`.

## 2. Live Host Validation (`Mac17,2`, 2026-11-30)
Captured from [host_universal_discovery.json](file:///Users/ayushmansharma/Downloads/FPS/OVERDRIVE/phase-4/evidence/host_universal_discovery.json):
- **Cyberpunk 2077** (`cyberpunk2077`): `mac_app_store`, `direct_app_bundle`, `installed_not_running`, `adapterAvailable: true`, `runtimeIntegrationVerified: true`.
- **STRAFTAT** (`steam.2386720`): Discovered automatically from Steam manifest `appmanifest_2386720.acf`, `steam`, `installed_not_running`, `adapterAvailable: false`, `runtimeIntegrationVerified: false`, Tier 1 monitoring + Session Readiness enabled.
- **Non-game MAS clutter filtered:** 6 non-game MAS apps present in `/Applications` (`Canva`, `CleanMyKeyboard`, `Pages Creator Studio`, `Telegram`, `VPN Proxy Master`, `WhatsApp`) were cleanly excluded after `LSApplicationCategoryType` verification.
- **Selectable Running Processes:** `171` live processes listed cleanly for manual selection fallback.

## 3. Runtime Capability Matrix

| Runtime / Source | Classification | Auto-Discovery | Live Running Tracking & PID Reuse Guard | Universal Telemetry & Readiness | Config Read/Write & Bench Parse | Live FPS Hook |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| Cyberpunk 2077 (Verified Adapter) | `mac_app_store` | Bundle ID | Yes (`pid` + `start_tvsec`/`start_tvusec`) | Yes | Yes (allowlisted & closed only) | Excluded (SIP/A-09) |
| Native / Standalone `.app` | `native_macos` / `standalone_app` | Manual `.app` / Registry | Yes | Yes | Unavailable (`UniversalFallbackAdapter`) | Excluded |
| Mac App Store Game (`_MASReceipt` + `*games*`) | `mac_app_store` | Shallow `/Applications` | Yes | Yes | Unavailable | Excluded |
| Steam macOS Game | `steam` | VDF + ACF | Yes (process match or manual link) | Yes | Unavailable | Excluded |
| Wine / CrossOver / Whisky | `wine` / `crossover` / `whisky` | Bottle + wrapper/Wine PIDs | Ambiguous until manually bound | Yes | Unavailable | Excluded |
| Emulators (PCSX2, RPCS3, Dolphin, Ryujinx, RetroArch) | `emulator` | Bundle / executable match | Ambiguous host container | Yes | Unavailable | Excluded |
| Manual Uninstalled / Unknown Process | `custom_unknown` | `listSelectableRunningProcesses()` | Yes | Yes | Unavailable | Excluded |
