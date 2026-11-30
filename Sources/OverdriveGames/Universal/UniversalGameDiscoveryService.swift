import Foundation
import OverdriveCore

public struct KnownEmulatorDescriptor: Sendable {
    public let emulatorId: String
    public let displayName: String
    public let bundleIdentifiers: [String]
    public let expectedExecutables: [String]
}

public enum KnownRuntimeCatalog {
    public static let knownEmulatorDescriptors: [KnownEmulatorDescriptor] = [
        KnownEmulatorDescriptor(
            emulatorId: "emulator.pcsx2",
            displayName: "PCSX2",
            bundleIdentifiers: ["net.pcsx2.pcsx2"],
            expectedExecutables: ["PCSX2", "pcsx2-qt"]
        ),
        KnownEmulatorDescriptor(
            emulatorId: "emulator.rpcs3",
            displayName: "RPCS3",
            bundleIdentifiers: ["net.rpcs3.rpcs3"],
            expectedExecutables: ["rpcs3", "RPCS3"]
        ),
        KnownEmulatorDescriptor(
            emulatorId: "emulator.dolphin",
            displayName: "Dolphin",
            bundleIdentifiers: ["org.dolphin-emu.dolphin"],
            expectedExecutables: ["Dolphin"]
        ),
        KnownEmulatorDescriptor(
            emulatorId: "emulator.ryujinx",
            displayName: "Ryujinx",
            bundleIdentifiers: ["org.ryujinx.Ryujinx"],
            expectedExecutables: ["Ryujinx"]
        ),
        KnownEmulatorDescriptor(
            emulatorId: "emulator.retroarch",
            displayName: "RetroArch",
            bundleIdentifiers: ["com.libretro.RetroArch"],
            expectedExecutables: ["RetroArch"]
        )
    ]

    public static let wineHelperExecutableNames: Set<String> = [
        "wine", "wine64", "wine-preloader", "wine64-preloader", "wineserver"
    ]

    public static let wrapperHostBundleIDs: Set<String> = [
        "com.codeweavers.CrossOver",
        "com.isaacmarovitz.Whisky"
    ]
}

public struct UniversalDiscoverySnapshot: Codable, Sendable, Equatable {
    public let capturedAtUTC: String
    public let games: [UniversalGameIdentity]
    public let steamManifests: [SteamInstalledAppManifest]
    public let translationBottles: [TranslationBottleInfo]
    public let selectableRunningProcessesCount: Int
    public let ambiguityNotices: [String]
}

/// Bounded universal discovery & manual game selection service.
/// Works independently of the Cyberpunk adapter and never requires Full Disk Access or full-disk scans.
public final class UniversalGameDiscoveryService: @unchecked Sendable {
    private let lock = NSLock()
    private let source: UniversalDiscoveryEnvironmentSource
    private let verifiedDefinitions: [KnownGameDefinition]
    private let homeDirectory: URL
    private let verifiedAdapterIDs: Set<String>
    private var customRegistrations: [String: CustomGameRegistration] = [:]
    private var previousPIDIdentities: [String: UniversalProcessIdentity] = [:]

    public init(
        source: UniversalDiscoveryEnvironmentSource = MacOSUniversalDiscoverySource(),
        verifiedDefinitions: [KnownGameDefinition] = GameRegistry.verifiedGames,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        verifiedAdapterIDs: Set<String> = ["cyberpunk2077"],
        initialCustomGames: [CustomGameRegistration] = []
    ) {
        self.source = source
        self.verifiedDefinitions = verifiedDefinitions
        self.homeDirectory = homeDirectory
        self.verifiedAdapterIDs = verifiedAdapterIDs
        for reg in initialCustomGames {
            self.customRegistrations[reg.gameId] = reg
        }
    }

    // MARK: - Manual Game Registration & Reconnection (§7)

    public func registerApplicationBundle(at appPath: String, customName: String? = nil) throws -> CustomGameRegistration {
        guard source.directoryExists(appPath), appPath.hasSuffix(".app") else {
            throw OverdriveError.invalidArgument("Expected valid .app bundle directory at \(appPath)")
        }
        let info = source.readBundleInfo(appPath)
        let title = (customName?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? info.displayName
            ?? URL(fileURLWithPath: appPath).deletingPathExtension().lastPathComponent
        let exeName = info.executablePath.map { URL(fileURLWithPath: $0).lastPathComponent }
        let runtime: GameRuntimeClassification = info.isMAS ? .macAppStore : .standaloneApp
        let now = OverdriveClock.wallClockISO8601()
        let gid = "custom.\(UUID().uuidString.lowercased())"

        let reg = CustomGameRegistration(
            gameId: gid,
            displayName: title,
            bundleIdentifier: info.bundleId,
            applicationPath: appPath,
            executablePath: info.executablePath,
            executableName: exeName,
            runtimeClassification: runtime,
            launcherClassification: .manualSelection,
            createdAtUTC: now,
            updatedAtUTC: now
        )
        lock.withLock {
            customRegistrations[gid] = reg
        }
        return reg
    }

    public func registerRunningProcess(_ process: RunningProcessRecord, customName: String? = nil) throws -> CustomGameRegistration {
        let exeName = process.executablePath.map { URL(fileURLWithPath: $0).lastPathComponent }
        let fallbackName = exeName ?? process.localizedName ?? "PID \(process.pid)"
        let title = (customName?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? fallbackName
        let runtime = inferRuntime(for: process)
        let now = OverdriveClock.wallClockISO8601()
        let gid = "custom.\(UUID().uuidString.lowercased())"

        let reg = CustomGameRegistration(
            gameId: gid,
            displayName: title,
            bundleIdentifier: process.bundleIdentifier,
            applicationPath: process.bundleURLPath,
            executablePath: process.executablePath,
            executableName: exeName,
            runtimeClassification: runtime,
            launcherClassification: .manualSelection,
            createdAtUTC: now,
            updatedAtUTC: now
        )
        lock.withLock {
            customRegistrations[gid] = reg
        }
        return reg
    }

    public func registerCustomEntry(_ registration: CustomGameRegistration) {
        lock.withLock {
            customRegistrations[registration.gameId] = registration
        }
    }

    public func renameCustomEntry(gameId: String, newName: String) throws -> CustomGameRegistration {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw OverdriveError.invalidArgument("Custom game name cannot be empty")
        }
        return try lock.withLock {
            guard var entry = customRegistrations[gameId] else {
                throw OverdriveError.invalidArgument("Unknown custom game ID: \(gameId)")
            }
            entry.displayName = trimmed
            entry.updatedAtUTC = OverdriveClock.wallClockISO8601()
            customRegistrations[gameId] = entry
            return entry
        }
    }

    public func forgetCustomEntry(gameId: String) -> Bool {
        lock.withLock {
            customRegistrations.removeValue(forKey: gameId) != nil
        }
    }

    public func listCustomEntries() -> [CustomGameRegistration] {
        lock.withLock {
            customRegistrations.values.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        }
    }

    public func listSelectableRunningProcesses() -> [RunningProcessRecord] {
        let selfPid = getpid()
        return source.runningProcesses().filter { rec in
            rec.pid != selfPid && rec.pid > 0
        }
    }

    // MARK: - Bounded Discovery Scan

    public func discoverAll() -> UniversalDiscoverySnapshot {
        let running = source.runningProcesses()
        var results: [UniversalGameIdentity] = []
        var ambiguityNotices: [String] = []

        // 1. Custom manually registered entries first (always honored & reconnected across relaunches)
        var trackedBundleIDs: Set<String> = []
        var trackedExePaths: Set<String> = []
        for reg in listCustomEntries() {
            let identity = resolveCustomRegistration(reg, running: running)
            if identity.runningStatus == .identityUncertain {
                ambiguityNotices.append("\(reg.displayName): \(identity.attributionNote)")
            }
            if let bid = reg.bundleIdentifier { trackedBundleIDs.insert(bid) }
            if let ep = reg.executablePath { trackedExePaths.insert(ep) }
            results.append(identity)
        }

        // 2. Verified native game adapters (e.g. Cyberpunk 2077)
        for def in verifiedDefinitions {
            let identity = resolveVerifiedDefinition(def, running: running)
            for bid in def.bundleIdentifiers { trackedBundleIDs.insert(bid) }
            if let ep = identity.executablePath { trackedExePaths.insert(ep) }
            results.append(identity)
        }

        // 3. Steam library manifests (bounded reads of libraryfolders.vdf + appmanifest_*.acf)
        let steamManifests = discoverSteamManifests()
        for app in steamManifests {
            if results.contains(where: { $0.applicationPath == app.installPath || $0.displayName == app.name }) {
                continue
            }
            let identity = resolveSteamManifest(app, running: running, ambiguityNotices: &ambiguityNotices)
            results.append(identity)
        }

        // 4. Wine / CrossOver / Whisky bottles & active translation processes
        let bottles = discoverTranslationBottles()
        let wineProcesses = running.filter { isWineOrTranslationProcess($0) }
        if !wineProcesses.isEmpty || !bottles.isEmpty {
            let hostBundleMatches = running.filter {
                guard let bid = $0.bundleIdentifier else { return false }
                return KnownRuntimeCatalog.wrapperHostBundleIDs.contains(bid)
            }
            for host in hostBundleMatches {
                let isCrossOver = host.bundleIdentifier == "com.codeweavers.CrossOver"
                let rt: GameRuntimeClassification = isCrossOver ? .crossOver : .whisky
                let lt: GameLauncherClassification = isCrossOver ? .crossOver : .whisky
                let childGroup = associatedWineChildren(parentPid: host.pid, allRunning: running)
                let note = childGroup.isEmpty
                    ? "Translation wrapper running without active Wine game child; wrapper is not treated as the game itself."
                    : "Translation wrapper with \(childGroup.count) Wine/GPTK child process(es); use manual process selection to attach specific target."
                ambiguityNotices.append(note)
                results.append(UniversalGameIdentity(
                    gameId: isCrossOver ? "runtime.crossover" : "runtime.whisky",
                    displayName: host.localizedName ?? (isCrossOver ? "CrossOver" : "Whisky"),
                    bundleIdentifier: host.bundleIdentifier,
                    applicationPath: host.bundleURLPath,
                    executablePath: host.executablePath,
                    executableName: host.executablePath.map { URL(fileURLWithPath: $0).lastPathComponent },
                    runtimeClassification: rt,
                    launcherClassification: lt,
                    installationStatus: .installed,
                    runningStatus: .identityUncertain,
                    processIdentity: nil,
                    associatedProcessGroup: childGroup,
                    detectionConfidence: .low,
                    detectionEvidence: ["translation_wrapper_host", "wine_children=\(childGroup.count)"],
                    adapterId: nil,
                    adapterAvailable: false,
                    runtimeIntegrationVerified: false,
                    supportedCapabilities: .universalOnly,
                    isCustomRegistered: false,
                    attributionNote: note
                ))
            }
            // Standalone Wine processes not under CrossOver/Whisky bundle
            let orphanWine = wineProcesses.filter { wp in
                !hostBundleMatches.contains(where: { $0.pid == wp.pid || $0.pid == wp.ppid })
            }
            if !orphanWine.isEmpty {
                let members = orphanWine.map {
                    AssociatedProcessMember(
                        pid: $0.pid,
                        ppid: $0.ppid,
                        executableName: $0.executablePath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? ($0.localizedName ?? "wine"),
                        bundleIdentifier: $0.bundleIdentifier,
                        role: "wine_runtime_process"
                    )
                }
                let msg = "Unattributed Wine runtime process(es) detected (\(orphanWine.count)); manual target selection required."
                ambiguityNotices.append(msg)
                results.append(UniversalGameIdentity(
                    gameId: "runtime.wine.unattributed",
                    displayName: "Wine Session (Manual Attribution)",
                    bundleIdentifier: nil,
                    applicationPath: nil,
                    executablePath: orphanWine.first?.executablePath,
                    executableName: orphanWine.first?.executablePath.map { URL(fileURLWithPath: $0).lastPathComponent },
                    runtimeClassification: .wine,
                    launcherClassification: .wineCLI,
                    installationStatus: .runningUninstalled,
                    runningStatus: .identityUncertain,
                    processIdentity: nil,
                    associatedProcessGroup: members,
                    detectionConfidence: .low,
                    detectionEvidence: ["wine_executable_detected", "ambiguous_guest_game"],
                    adapterId: nil,
                    adapterAvailable: false,
                    runtimeIntegrationVerified: false,
                    supportedCapabilities: .universalOnly,
                    isCustomRegistered: false,
                    attributionNote: msg
                ))
            }
        }

        // 5. Known Emulator applications (PCSX2, RPCS3, Dolphin, Ryujinx, RetroArch)
        for emu in KnownRuntimeCatalog.knownEmulatorDescriptors {
            if let emuIdentity = resolveEmulator(emu, running: running) {
                if let bid = emuIdentity.bundleIdentifier { trackedBundleIDs.insert(bid) }
                if emuIdentity.runningStatus == .identityUncertain {
                    ambiguityNotices.append(emuIdentity.attributionNote)
                }
                results.append(emuIdentity)
            }
        }

        // 6. Discovered /Applications Mac App Store & standalone bundles not yet listed
        for appDir in ["/Applications", homeDirectory.appendingPathComponent("Applications", isDirectory: true).path] {
            for appPath in source.shallowAppBundles(in: appDir) {
                let info = source.readBundleInfo(appPath)
                guard info.isMAS else { continue }
                if let cat = source.bundleCategoryType(appPath), !cat.lowercased().contains("games") {
                    continue
                }
                if let bid = info.bundleId, trackedBundleIDs.contains(bid) { continue }
                if let bid = info.bundleId, GameRegistry.knownLauncherBundleIDs.contains(bid) || KnownRuntimeCatalog.wrapperHostBundleIDs.contains(bid) { continue }
                let match = running.first { rec in
                    (info.bundleId != nil && rec.bundleIdentifier == info.bundleId) || (info.executablePath != nil && rec.executablePath == info.executablePath)
                }
                let gid = "mas.\(info.bundleId ?? URL(fileURLWithPath: appPath).deletingPathExtension().lastPathComponent)"
                let pidId = match.map(makeProcessIdentity)
                results.append(UniversalGameIdentity(
                    gameId: gid,
                    displayName: info.displayName ?? URL(fileURLWithPath: appPath).deletingPathExtension().lastPathComponent,
                    bundleIdentifier: info.bundleId,
                    applicationPath: appPath,
                    executablePath: info.executablePath,
                    executableName: info.executablePath.map { URL(fileURLWithPath: $0).lastPathComponent },
                    runtimeClassification: .macAppStore,
                    launcherClassification: .directAppBundle,
                    installationStatus: .installed,
                    runningStatus: match != nil ? .running : .installedNotRunning,
                    processIdentity: pidId,
                    associatedProcessGroup: [],
                    detectionConfidence: match != nil ? .high : .medium,
                    detectionEvidence: ["mas_receipt_present", "shallow_applications_scan"],
                    adapterId: nil,
                    adapterAvailable: false,
                    runtimeIntegrationVerified: true,
                    supportedCapabilities: .universalOnly,
                    isCustomRegistered: false,
                    attributionNote: "Mac App Store application with universal monitoring & Session Readiness support."
                ))
            }
        }

        return UniversalDiscoverySnapshot(
            capturedAtUTC: OverdriveClock.wallClockISO8601(),
            games: results,
            steamManifests: steamManifests,
            translationBottles: bottles,
            selectableRunningProcessesCount: listSelectableRunningProcesses().count,
            ambiguityNotices: ambiguityNotices
        )
    }

    // MARK: - Resolution Helpers

    private func resolveCustomRegistration(_ reg: CustomGameRegistration, running: [RunningProcessRecord]) -> UniversalGameIdentity {
        let installedExists = reg.applicationPath.map { source.directoryExists($0) }
            ?? reg.executablePath.map { source.fileExists($0) }
            ?? false

        let matches = running.filter { rec in
            if let bid = reg.bundleIdentifier, let rbid = rec.bundleIdentifier, bid == rbid {
                if let expectedExe = reg.executableName {
                    let rExe = rec.executablePath.map { URL(fileURLWithPath: $0).lastPathComponent }
                    return rExe == nil || rExe == expectedExe
                }
                return true
            }
            if let ep = reg.executablePath, let rep = rec.executablePath, ep == rep {
                return true
            }
            return false
        }

        return buildResolvedIdentity(
            gameId: reg.gameId,
            displayName: reg.displayName,
            bundleIdentifier: reg.bundleIdentifier,
            applicationPath: reg.applicationPath,
            expectedExecutablePath: reg.executablePath,
            expectedExecutableName: reg.executableName,
            runtime: reg.runtimeClassification,
            launcher: reg.launcherClassification,
            installed: installedExists,
            matches: matches,
            adapterId: reg.bundleIdentifier.flatMap { bid in verifiedDefinitions.first(where: { $0.bundleIdentifiers.contains(bid) })?.gameId },
            runtimeIntegrationVerified: (reg.runtimeClassification == .nativeMacOS || reg.runtimeClassification == .macAppStore || reg.runtimeClassification == .standaloneApp),
            isCustom: true,
            evidencePrefix: ["manual_custom_registration"]
        )
    }

    private func resolveVerifiedDefinition(_ def: KnownGameDefinition, running: [RunningProcessRecord]) -> UniversalGameIdentity {
        var installedPath: String?
        for bid in def.bundleIdentifiers {
            if let p = source.installedApplicationPath(bundleIdentifier: bid) {
                installedPath = p
                break
            }
        }
        let masReceipt = installedPath.map { source.fileExists(URL(fileURLWithPath: $0).appendingPathComponent("Contents/_MASReceipt/receipt").path) } ?? false
        let matches = running.filter { rec in
            guard let bid = rec.bundleIdentifier else { return false }
            return def.bundleIdentifiers.contains(bid) && !GameRegistry.knownLauncherBundleIDs.contains(bid)
        }
        let hasAdapter = verifiedAdapterIDs.contains(def.gameId)
        return buildResolvedIdentity(
            gameId: def.gameId,
            displayName: def.displayName,
            bundleIdentifier: def.bundleIdentifiers.first,
            applicationPath: installedPath,
            expectedExecutablePath: installedPath.flatMap { source.readBundleInfo($0).executablePath },
            expectedExecutableName: def.expectedExecutableName,
            runtime: masReceipt ? .macAppStore : .nativeMacOS,
            launcher: .directAppBundle,
            installed: installedPath != nil,
            matches: matches,
            adapterId: hasAdapter ? def.gameId : nil,
            runtimeIntegrationVerified: true,
            isCustom: false,
            evidencePrefix: ["verified_game_registry"]
        )
    }

    private func resolveSteamManifest(
        _ app: SteamInstalledAppManifest,
        running: [RunningProcessRecord],
        ambiguityNotices: inout [String]
    ) -> UniversalGameIdentity {
        let matches = running.filter { rec in
            if let bid = rec.bundleIdentifier, GameRegistry.knownLauncherBundleIDs.contains(bid) { return false }
            guard let ep = rec.executablePath else { return false }
            return ep.hasPrefix(app.installPath + "/") || ep == app.installPath
        }
        if matches.count > 1 {
            ambiguityNotices.append("Steam game '\(app.name)' has \(matches.count) processes inside \(app.installDirName); confirm target process.")
        }
        return buildResolvedIdentity(
            gameId: "steam.\(app.appId)",
            displayName: app.name,
            bundleIdentifier: matches.first?.bundleIdentifier,
            applicationPath: app.installPath,
            expectedExecutablePath: matches.first?.executablePath,
            expectedExecutableName: matches.first?.executablePath.map { URL(fileURLWithPath: $0).lastPathComponent },
            runtime: .steam,
            launcher: .steam,
            installed: source.directoryExists(app.installPath),
            matches: matches,
            adapterId: nil,
            runtimeIntegrationVerified: false,
            isCustom: false,
            evidencePrefix: ["steam_appmanifest_\(app.appId)"]
        )
    }

    private func resolveEmulator(_ emu: KnownEmulatorDescriptor, running: [RunningProcessRecord]) -> UniversalGameIdentity? {
        var installedPath: String?
        for bid in emu.bundleIdentifiers {
            if let p = source.installedApplicationPath(bundleIdentifier: bid) {
                installedPath = p
                break
            }
        }
        let matches = running.filter { rec in
            if let bid = rec.bundleIdentifier, emu.bundleIdentifiers.contains(bid) { return true }
            let exe = rec.executablePath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? ""
            return emu.expectedExecutables.contains(exe)
        }
        guard installedPath != nil || !matches.isEmpty else { return nil }

        let children: [AssociatedProcessMember] = matches.flatMap { m in
            associatedWineChildren(parentPid: m.pid, allRunning: running)
        }
        let procId = matches.count == 1 ? matches.first.map(makeProcessIdentity) : nil
        // Note: An emulator frontend cannot verify which ROM/ISO guest is running automatically.
        let status: GameDetectionStatus = matches.isEmpty ? (installedPath != nil ? .installedNotRunning : .notRunning) : .identityUncertain
        let note = matches.isEmpty
            ? "Emulator installed; guest ROM/game title cannot be inferred until launched and selected."
            : "Emulator process detected; guest title is not verified automatically. Universal telemetry attaches to emulator process."

        return UniversalGameIdentity(
            gameId: emu.emulatorId,
            displayName: emu.displayName,
            bundleIdentifier: emu.bundleIdentifiers.first,
            applicationPath: installedPath,
            executablePath: matches.first?.executablePath,
            executableName: matches.first?.executablePath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? emu.expectedExecutables.first,
            runtimeClassification: .emulator,
            launcherClassification: .emulatorFrontend,
            installationStatus: installedPath != nil ? .installed : .runningUninstalled,
            runningStatus: status,
            processIdentity: procId,
            associatedProcessGroup: children,
            detectionConfidence: matches.isEmpty ? .medium : .low,
            detectionEvidence: ["emulator_catalog", installedPath != nil ? "bundle_installed" : "process_only"],
            adapterId: nil,
            adapterAvailable: false,
            runtimeIntegrationVerified: false,
            supportedCapabilities: .universalOnly,
            isCustomRegistered: false,
            attributionNote: note
        )
    }

    private func buildResolvedIdentity(
        gameId: String,
        displayName: String,
        bundleIdentifier: String?,
        applicationPath: String?,
        expectedExecutablePath: String?,
        expectedExecutableName: String?,
        runtime: GameRuntimeClassification,
        launcher: GameLauncherClassification,
        installed: Bool,
        matches: [RunningProcessRecord],
        adapterId: String?,
        runtimeIntegrationVerified: Bool,
        isCustom: Bool,
        evidencePrefix: [String]
    ) -> UniversalGameIdentity {
        let caps = GameCapabilitiesSet(
            universalSystemMonitoring: true,
            sessionReadinessAdvisory: true,
            manualProcessAttachment: true,
            adapterConfigRead: adapterId != nil,
            adapterBenchmarkParse: adapterId != nil,
            adapterConfigWrite: false,
            liveFPSAvailable: false
        )

        if matches.count == 1, let match = matches.first {
            let pidIdentity = makeProcessIdentity(match)
            var reasons = evidencePrefix + ["running_process_pid=\(match.pid)"]
            var pidReused = false
            lock.withLock {
                if let prev = previousPIDIdentities[gameId],
                   prev.pid == pidIdentity.pid,
                   (prev.startTimeSec != pidIdentity.startTimeSec || prev.startTimeUsec != pidIdentity.startTimeUsec) {
                    pidReused = true
                    reasons.append("pid_reused_or_relaunched")
                }
                previousPIDIdentities[gameId] = pidIdentity
            }

            let exeMatches: Bool = {
                guard let exp = expectedExecutableName else { return true }
                return pidIdentity.executableName == exp
            }()
            if exeMatches { reasons.append("executable_verified") }

            let status: GameDetectionStatus = (pidReused || !exeMatches) ? .identityUncertain : .running
            let confidence: DetectionConfidence = (pidReused || !exeMatches) ? .low : .high
            let note = pidReused
                ? "PID reuse or relaunch detected via start timestamp change; manual confirmation advised."
                : "Running process identified; active 3D rendering is not inferred from process existence alone."

            return UniversalGameIdentity(
                gameId: gameId,
                displayName: displayName,
                bundleIdentifier: match.bundleIdentifier ?? bundleIdentifier,
                applicationPath: applicationPath ?? match.bundleURLPath,
                executablePath: match.executablePath ?? expectedExecutablePath,
                executableName: pidIdentity.executableName ?? expectedExecutableName,
                runtimeClassification: runtime,
                launcherClassification: launcher,
                installationStatus: installed ? .installed : .runningUninstalled,
                runningStatus: status,
                processIdentity: pidIdentity,
                associatedProcessGroup: [],
                detectionConfidence: confidence,
                detectionEvidence: reasons,
                adapterId: adapterId,
                adapterAvailable: adapterId != nil,
                runtimeIntegrationVerified: runtimeIntegrationVerified,
                supportedCapabilities: caps,
                isCustomRegistered: isCustom,
                attributionNote: note
            )
        }

        if matches.count > 1 {
            let members = matches.map {
                AssociatedProcessMember(
                    pid: $0.pid,
                    ppid: $0.ppid,
                    executableName: $0.executablePath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? ($0.localizedName ?? "unknown"),
                    bundleIdentifier: $0.bundleIdentifier,
                    role: "ambiguous_candidate"
                )
            }
            return UniversalGameIdentity(
                gameId: gameId,
                displayName: displayName,
                bundleIdentifier: bundleIdentifier,
                applicationPath: applicationPath,
                executablePath: expectedExecutablePath,
                executableName: expectedExecutableName,
                runtimeClassification: runtime,
                launcherClassification: launcher,
                installationStatus: installed ? .installed : .runningUninstalled,
                runningStatus: .identityUncertain,
                processIdentity: nil,
                associatedProcessGroup: members,
                detectionConfidence: .low,
                detectionEvidence: evidencePrefix + ["multiple_matching_processes(\(matches.count))"],
                adapterId: adapterId,
                adapterAvailable: adapterId != nil,
                runtimeIntegrationVerified: runtimeIntegrationVerified,
                supportedCapabilities: caps,
                isCustomRegistered: isCustom,
                attributionNote: "Multiple candidate processes matched (\(matches.count)); select target process manually."
            )
        }

        return UniversalGameIdentity(
            gameId: gameId,
            displayName: displayName,
            bundleIdentifier: bundleIdentifier,
            applicationPath: applicationPath,
            executablePath: expectedExecutablePath,
            executableName: expectedExecutableName,
            runtimeClassification: runtime,
            launcherClassification: launcher,
            installationStatus: installed ? .installed : .notInstalled,
            runningStatus: installed ? .installedNotRunning : .notRunning,
            processIdentity: nil,
            associatedProcessGroup: [],
            detectionConfidence: installed ? .high : .none,
            detectionEvidence: evidencePrefix + [installed ? "installed_on_disk" : "not_found"],
            adapterId: adapterId,
            adapterAvailable: adapterId != nil,
            runtimeIntegrationVerified: runtimeIntegrationVerified,
            supportedCapabilities: caps,
            isCustomRegistered: isCustom,
            attributionNote: installed ? "Installed and ready for monitoring upon launch." : "Not currently installed or running."
        )
    }

    private func discoverSteamManifests() -> [SteamInstalledAppManifest] {
        let steamRoot = homeDirectory.appendingPathComponent("Library/Application Support/Steam", isDirectory: true)
        let libraryVDF = steamRoot.appendingPathComponent("steamapps/libraryfolders.vdf").path
        var libraryPaths: [String] = []
        if source.directoryExists(steamRoot.appendingPathComponent("steamapps").path) {
            libraryPaths.append(steamRoot.path)
        }
        if let vdfText = source.readSmallUTF8File(libraryVDF, maxBytes: 512 * 1024) {
            for p in ValveVDFParser.parseSteamLibraryPaths(vdfContent: vdfText) where !libraryPaths.contains(p) {
                libraryPaths.append(p)
            }
        }

        var manifests: [SteamInstalledAppManifest] = []
        for libRoot in libraryPaths.prefix(8) {
            let steamapps = URL(fileURLWithPath: libRoot).appendingPathComponent("steamapps", isDirectory: true).path
            guard source.directoryExists(steamapps) else { continue }
            let acfFiles = ((try? FileManager.default.contentsOfDirectory(atPath: steamapps)) ?? [])
                .filter { $0.hasPrefix("appmanifest_") && $0.hasSuffix(".acf") }
                .sorted()
            for fname in acfFiles {
                let fullACF = URL(fileURLWithPath: steamapps).appendingPathComponent(fname).path
                if let text = source.readSmallUTF8File(fullACF, maxBytes: 256 * 1024),
                   let parsed = ValveVDFParser.parseAppManifest(acfContent: text, libraryRootPath: libRoot) {
                    // Skip Steamworks Common Redistributables / Proton runtimes as primary games
                    if parsed.appId != "228980" && !parsed.name.localizedCaseInsensitiveContains("Steamworks Common") {
                        manifests.append(parsed)
                    }
                }
            }
        }
        return manifests
    }

    private func discoverTranslationBottles() -> [TranslationBottleInfo] {
        var bottles: [TranslationBottleInfo] = []
        let crossoverDir = homeDirectory.appendingPathComponent("Library/Application Support/CrossOver/Bottles", isDirectory: true).path
        for b in source.shallowDirectoryNames(in: crossoverDir) {
            let bp = URL(fileURLWithPath: crossoverDir).appendingPathComponent(b, isDirectory: true).path
            if source.fileExists(URL(fileURLWithPath: bp).appendingPathComponent("cxbottle.conf").path) || source.directoryExists(bp) {
                bottles.append(TranslationBottleInfo(runtime: .crossOver, bottleName: b, bottlePath: bp))
            }
        }
        let whiskyDir = homeDirectory.appendingPathComponent("Library/Containers/com.isaacmarovitz.Whisky/Bottles", isDirectory: true).path
        for b in source.shallowDirectoryNames(in: whiskyDir) {
            let bp = URL(fileURLWithPath: whiskyDir).appendingPathComponent(b, isDirectory: true).path
            bottles.append(TranslationBottleInfo(runtime: .whisky, bottleName: b, bottlePath: bp))
        }
        return bottles
    }

    private func inferRuntime(for process: RunningProcessRecord) -> GameRuntimeClassification {
        if let bid = process.bundleIdentifier {
            if KnownRuntimeCatalog.knownEmulatorDescriptors.contains(where: { $0.bundleIdentifiers.contains(bid) }) {
                return .emulator
            }
        }
        if let ep = process.executablePath {
            if isWineOrTranslationProcess(process) {
                if ep.contains("CrossOver") { return .crossOver }
                if ep.contains("Whisky") { return .whisky }
                return .wine
            }
            if ep.contains("/steamapps/common/") { return .steam }
        }
        if let bp = process.bundleURLPath {
            let mas = URL(fileURLWithPath: bp).appendingPathComponent("Contents/_MASReceipt/receipt").path
            if source.fileExists(mas) { return .macAppStore }
            return .nativeMacOS
        }
        return .customUnknown
    }

    private func isWineOrTranslationProcess(_ rec: RunningProcessRecord) -> Bool {
        if let bid = rec.bundleIdentifier, KnownRuntimeCatalog.wrapperHostBundleIDs.contains(bid) {
            return true
        }
        let exe = rec.executablePath.map { URL(fileURLWithPath: $0).lastPathComponent.lowercased() } ?? ""
        if KnownRuntimeCatalog.wineHelperExecutableNames.contains(exe) || exe.contains("wine") || exe.hasSuffix(".exe") {
            return true
        }
        return false
    }

    private func associatedWineChildren(parentPid: Int32, allRunning: [RunningProcessRecord]) -> [AssociatedProcessMember] {
        allRunning.compactMap { rec in
            guard rec.ppid == parentPid || (rec.executablePath?.contains("wine") == true && rec.pid != parentPid) else {
                return nil
            }
            let exe = rec.executablePath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? (rec.localizedName ?? "helper")
            return AssociatedProcessMember(
                pid: rec.pid,
                ppid: rec.ppid,
                executableName: exe,
                bundleIdentifier: rec.bundleIdentifier,
                role: exe.contains("wineserver") ? "wineserver" : "runtime_child"
            )
        }
    }

    private func makeProcessIdentity(_ rec: RunningProcessRecord) -> UniversalProcessIdentity {
        UniversalProcessIdentity(
            pid: rec.pid,
            ppid: rec.ppid,
            startTimeSec: rec.startTimeSec,
            startTimeUsec: rec.startTimeUsec,
            executablePath: rec.executablePath,
            executableName: rec.executablePath.map { URL(fileURLWithPath: $0).lastPathComponent },
            bundleIdentifier: rec.bundleIdentifier
        )
    }
}
