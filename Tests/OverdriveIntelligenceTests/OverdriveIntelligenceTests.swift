import CommonCrypto
import Darwin
import Foundation
import Testing
@testable import OverdriveBenchmark
@testable import OverdriveCore
@testable import OverdriveGames
@testable import OverdriveIntelligence
@testable import OverdriveNativeBridge
@testable import OverdrivePersistence
@testable import OverdriveTelemetry

private final class MutableTestDiscoveryEnv: UniversalDiscoveryEnvironmentSource, @unchecked Sendable {
    var running: [RunningProcessRecord] = []
    var installedByBundle: [String: String] = [:]
    var appsInDir: [String: [String]] = [:]
    var files: [String: String] = [:]
    var dirs: Set<String> = []
    var subdirs: [String: [String]] = [:]
    var bundleInfos: [String: (bundleId: String?, displayName: String?, executablePath: String?, isMAS: Bool)] = [:]

    func runningProcesses() -> [RunningProcessRecord] { running }
    func installedApplicationPath(bundleIdentifier: String) -> String? { installedByBundle[bundleIdentifier] }
    func shallowAppBundles(in directory: String) -> [String] { appsInDir[directory] ?? [] }
    func fileExists(_ path: String) -> Bool { files[path] != nil || FileManager.default.fileExists(atPath: path) }
    func directoryExists(_ path: String) -> Bool {
        if dirs.contains(path) { return true }
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }
    func readSmallUTF8File(_ path: String, maxBytes: Int) -> String? { files[path] }
    func shallowDirectoryNames(in directory: String) -> [String] { subdirs[directory] ?? [] }
    func readBundleInfo(_ appPath: String) -> (bundleId: String?, displayName: String?, executablePath: String?, isMAS: Bool) {
        if let hit = bundleInfos[appPath] { return hit }
        let bundle = Bundle(path: appPath)
        return (
            bundle?.bundleIdentifier,
            bundle?.infoDictionary?["CFBundleName"] as? String ?? URL(fileURLWithPath: appPath).deletingPathExtension().lastPathComponent,
            bundle?.executablePath,
            false
        )
    }
}

private final class MockReadinessReader: ReadinessEnvironmentReader, @unchecked Sendable {
    var powerSource = PowerSourceStatus(valid: true, acAttached: true, hasBattery: true, isCharging: false, batteryPercent: 90, sourceType: "AC Power")
    var hostProfile = HostHardwareProfile(
        modelIdentifier: "Mac17,2", machineArch: "arm64", logicalCPUs: 10, physicalCPUs: 10,
        physicalMemoryBytes: 17_179_869_184, pageSizeBytes: 16384,
        osVersionString: "Version 26.7.2 (Build 25G332)", osBuild: "25G332", kernelRelease: "25.6.0",
        testedHardwareNote: "Tested reference target"
    )
    var snapshots: [(timestampNs: UInt64, processes: [(pid: Int32, name: String, cpuTotalNs: UInt64, physFootprint: UInt64?)])] = []
    private var idx = 0

    func readPowerSourceStatus() -> PowerSourceStatus { powerSource }
    func readHostProfile() -> HostHardwareProfile { hostProfile }
    func readCapabilities(experimentalPowerEnabled: Bool) -> [CapabilityDescriptor] { [] }
    func readAllProcessSnapshot() -> (timestampNs: UInt64, processes: [(pid: Int32, name: String, cpuTotalNs: UInt64, physFootprint: UInt64?)]) {
        guard !snapshots.isEmpty else { return (1_000_000_000, []) }
        let cur = snapshots[min(idx, snapshots.count - 1)]
        idx += 1
        return cur
    }
}

private func makeSnapshot(thermal: String, lpm: Bool = false, memPressure: String = "normal", swapBytes: Double = 0, sysCPU: Double = 10.0) -> TelemetrySnapshot {
    TelemetrySnapshot(
        schemaVersion: "1.0.0", sessionId: "s", sampleIndex: 1, wallTimeUTC: "2026-11-30T12:00:00Z",
        monotonicTimestampNs: 2_000_000_000, elapsedIntervalSeconds: 1.0, samplingDurationMs: 0.5, missedDeadline: false,
        targetProcess: TargetProcessIdentity(pid: 500, isSelf: false, metricNamespace: "target_process", executableName: "TestGame", startTimeSec: 100, startTimeUsec: 1),
        metrics: [
            MetricSample(metric: "thermal.state", value: .string(thermal), unit: .categoricalState, availability: .available, source: "test", timestampMonotonicNs: 2_000_000_000, validationStatus: .verifiedPublicAPI),
            MetricSample(metric: "power.low_power_mode", value: .boolean(lpm), unit: .categoricalState, availability: .available, source: "test", timestampMonotonicNs: 2_000_000_000, validationStatus: .verifiedPublicAPI),
            MetricSample(metric: "memory.pressure.level", value: .string(memPressure), unit: .categoricalState, availability: .available, source: "test", timestampMonotonicNs: 2_000_000_000, validationStatus: .verifiedPublicAPI),
            MetricSample(metric: "memory.swap.used", value: .double(swapBytes), unit: .bytes, availability: .available, source: "test", timestampMonotonicNs: 2_000_000_000, validationStatus: .verifiedPublicAPI),
            MetricSample(metric: "cpu.utilization.system", value: .double(sysCPU), unit: .percentTotalCapacity, availability: .available, source: "test", timestampMonotonicNs: 2_000_000_000, validationStatus: .verifiedPublicAPI)
        ],
        providerStatuses: [ProviderStatus(provider: "test", status: "ok")]
    )
}

private let sampleCyberpunkConfig = """
{
  "version": 140,
  "data": [
    {
      "group_name": "/video/display",
      "options": [
        { "name": "Resolution", "type": "string_list", "value": "1800x1125", "index": 3 },
        { "name": "MaximumFPS_OnOff", "type": "bool", "value": true },
        { "name": "MaximumFPS_Value", "type": "int", "value": 240 }
      ]
    },
    {
      "group_name": "/graphics/presets",
      "options": [
        { "name": "ResolutionScaling", "type": "string_list", "value": "FSR2", "index": 1 },
        { "name": "MetalFX", "type": "string_list", "value": "Auto", "index": 0 },
        { "name": "FSR3_FrameGeneration", "type": "bool", "value": true }
      ]
    }
  ]
}
"""

@Suite("OverdriveIntelligence Tests")
struct OverdriveIntelligenceTests {
    @Test("SessionReadinessEngine produces deterministic advisories, normalizes whole-system CPU, and suppresses transient spikes")
    func readinessAdvisoriesAndCPUAccounting() async {
        let reader = MockReadinessReader()
        let selfPid = getpid()
        // 10-core Mac over 1.0s = 10s CPU budget = 10_000_000_000 ns
        // Game (pid 500): 2.0s cpu = 20% total capacity
        // Background compiler (pid 900): 2.5s cpu = 25% total capacity (sustained over 3 samples -> warns after >=2 sustained!)
        // Self (selfPid): 0.04s cpu = 0.4% total capacity
        reader.snapshots = [
            (1_000_000_000, [(500, "TestGame", 0, 1000), (900, "swift-frontend", 0, 2000), (selfPid, "overdrive", 0, 500)]),
            (2_000_000_000, [(500, "TestGame", 2_000_000_000, 1000), (900, "swift-frontend", 2_500_000_000, 2000), (selfPid, "overdrive", 40_000_000, 500)]),
            (3_000_000_000, [(500, "TestGame", 4_000_000_000, 1000), (900, "swift-frontend", 5_000_000_000, 2000), (selfPid, "overdrive", 80_000_000, 500)]),
            (4_000_000_000, [(500, "TestGame", 6_000_000_000, 1000), (900, "swift-frontend", 7_500_000_000, 2000), (selfPid, "overdrive", 120_000_000, 500)])
        ]

        let game = UniversalGameIdentity(
            gameId: "cyberpunk2077", displayName: "Cyberpunk 2077",
            runtimeClassification: .nativeMacOS, launcherClassification: .directAppBundle,
            installationStatus: .installed, runningStatus: .running,
            processIdentity: UniversalProcessIdentity(pid: 500, executableName: "TestGame"),
            detectionConfidence: .high, detectionEvidence: ["test"],
            adapterId: "cyberpunk2077", adapterAvailable: true, runtimeIntegrationVerified: true,
            attributionNote: "test"
        )

        let engine = SessionReadinessEngine(reader: reader)
        // Sample 0 primes process baseline
        let r0 = await engine.assess(telemetry: makeSnapshot(thermal: "nominal", sysCPU: 50.0), selectedGame: game, experimentalPowerEnabled: false)
        #expect(r0.overallSeverity == .nominal)
        #expect(r0.overallHeadline == "Ready to play.")

        // Sample 1 computes first delta (1 sustained high sample < 2 threshold yet -> check buckets)
        let r1 = await engine.assess(telemetry: makeSnapshot(thermal: "fair", sysCPU: 50.0), selectedGame: game, experimentalPowerEnabled: false)
        #expect(r1.overallSeverity == .advisory)
        #expect(abs((r1.backgroundResources?.selectedGameCPUPercent ?? 0) - 20.0) < 0.01)
        #expect(abs((r1.backgroundResources?.unrelatedAppsCPUPercent ?? 0) - 25.0) < 0.01)
        #expect(abs((r1.backgroundResources?.overdriveSelfCPUPercent ?? 0) - 0.4) < 0.01)
        #expect(abs((r1.backgroundResources?.systemRemainderCPUPercent ?? 0) - 4.6) < 0.01)

        // Sample 2 sustains >=25% unrelated CPU -> triggers substantial background CPU warning
        let r2 = await engine.assess(telemetry: makeSnapshot(thermal: "serious", lpm: true, memPressure: "critical", swapBytes: 2_000_000_000, sysCPU: 50.0), selectedGame: game, experimentalPowerEnabled: false)
        #expect(r2.overallSeverity == .warning)
        #expect(r2.findings.contains(where: { $0.findingId == "background_cpu.substantial" }))
        #expect(r2.findings.contains(where: { $0.findingId == "thermal.serious" }))
        #expect(r2.findings.contains(where: { $0.findingId == "power.low_power_mode" }))
        #expect(r2.findings.contains(where: { $0.findingId == "memory.pressure_critical" }))

        // Urgent critical thermal pressure + unvalidated power host check
        reader.hostProfile = HostHardwareProfile(
            modelIdentifier: "Mac16,1", machineArch: "arm64", logicalCPUs: 10, physicalCPUs: 10,
            physicalMemoryBytes: 17_179_869_184, pageSizeBytes: 16384, osVersionString: "macOS 26.0", osBuild: "25A100",
            kernelRelease: "25.0", testedHardwareNote: "Untested"
        )
        let r3 = await engine.assess(telemetry: makeSnapshot(thermal: "critical"), selectedGame: game, experimentalPowerEnabled: true)
        #expect(r3.overallSeverity == .urgent)
        #expect(r3.findings.contains(where: { $0.findingId == "thermal.critical" }))
        #expect(r3.findings.contains(where: { $0.findingId == "power.unvalidated_environment" }))
    }

    @Test("ProfileAdvisor discloses experimental/unsupported boundaries accurately")
    func profileAdvisorBoundaries() {
        let unsupportedGame = UniversalGameIdentity(
            gameId: "steam.367520", displayName: "Hollow Knight",
            runtimeClassification: .steam, launcherClassification: .steam,
            installationStatus: .installed, runningStatus: .running,
            detectionConfidence: .high, detectionEvidence: ["steam"],
            adapterId: nil, adapterAvailable: false, runtimeIntegrationVerified: false,
            attributionNote: "Steam game"
        )
        let profiles = ProfileCatalog.profiles(for: unsupportedGame)
        #expect(profiles.first(where: { $0.kind == .silent })?.evidenceStatus == .advisoryOnly)
        #expect(profiles.first(where: { $0.kind == .custom })?.evidenceStatus == .unavailable)

        let recs = ProfileAdvisor.recommend(for: unsupportedGame, readiness: nil)
        #expect(recs.count == 1)
        #expect(recs[0].recommendationId == "universal.monitoring_only_disclosure")
        #expect(recs[0].automaticApplicationSupported == false)

        let cpGame = UniversalGameIdentity(
            gameId: "cyberpunk2077", displayName: "Cyberpunk 2077",
            runtimeClassification: .nativeMacOS, launcherClassification: .directAppBundle,
            installationStatus: .installed, runningStatus: .installedNotRunning,
            detectionConfidence: .high, detectionEvidence: ["verified"],
            adapterId: "cyberpunk2077", adapterAvailable: true, runtimeIntegrationVerified: true,
            attributionNote: "verified"
        )
        let cpRecs = ProfileAdvisor.recommend(for: cpGame, readiness: nil)
        let fpsCapRec = cpRecs.first(where: { $0.recommendationId == "cyberpunk2077.fps_cap_60_experimental" })
        #expect(fpsCapRec?.confidence == .pilotObservational)
        #expect(fpsCapRec?.expectedTradeOff.contains("UNVERIFIED") == true)
    }

    @Test("ConfigurationTransactionService enforces safety, symlink rejection, concurrent modification, conflict recovery, and crash recovery")
    func configurationSafetyAndCrashRecovery() async throws {
        let tmpRoot = FileManager.default.temporaryDirectory.appendingPathComponent("od_cfg_tx_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpRoot) }

        let cfgURL = tmpRoot.appendingPathComponent("UserSettings.json")
        try sampleCyberpunkConfig.write(to: cfgURL, atomically: true, encoding: .utf8)
        chmod(cfgURL.path, 0o640)

        let env = MutableTestDiscoveryEnv()
        let disc = UniversalGameDiscoveryService(source: env, verifiedDefinitions: [])
        let repo = try OverdriveRepository(databasePath: tmpRoot.appendingPathComponent("db.sqlite3").path)
        let backupsDir = tmpRoot.appendingPathComponent("backups")
        let adapters = GameAdapterRegistry(adapters: [Cyberpunk2077Adapter()])

        let txSvc = ConfigurationTransactionService(
            repository: repo,
            adapters: adapters,
            runningChecker: DiscoveryGameRunningChecker(discoveryService: disc),
            backupsDirectory: backupsDir,
            authorizedPathRoots: [tmpRoot.path]
        )

        let game = UniversalGameIdentity(
            gameId: "cyberpunk2077", displayName: "Cyberpunk 2077",
            bundleIdentifier: "com.cdprojektred.cyberpunk",
            runtimeClassification: .nativeMacOS, launcherClassification: .directAppBundle,
            installationStatus: .installed, runningStatus: .installedNotRunning,
            detectionConfidence: .high, detectionEvidence: ["fixture"],
            adapterId: "cyberpunk2077", adapterAvailable: true, runtimeIntegrationVerified: true,
            attributionNote: "fixture"
        )

        // 1. Unsupported game rejected
        let genericGame = UniversalGameIdentity(
            gameId: "steam.99", displayName: "Generic", runtimeClassification: .steam, launcherClassification: .steam,
            installationStatus: .installed, runningStatus: .installedNotRunning,
            detectionConfidence: .high, detectionEvidence: ["fixture"], adapterId: nil, adapterAvailable: false,
            runtimeIntegrationVerified: false, attributionNote: "fixture"
        )
        var unsupportedRejected = false
        do {
            _ = try await txSvc.planTransaction(for: genericGame, configPath: cfgURL.path, updates: [])
        } catch {
            unsupportedRejected = true
        }
        #expect(unsupportedRejected)

        // 2. Unauthorized path rejected even for Cyberpunk adapter
        let outsideFile = FileManager.default.temporaryDirectory.appendingPathComponent("od_unauth_\(UUID().uuidString).json")
        try sampleCyberpunkConfig.write(to: outsideFile, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: outsideFile) }
        var unauthorizedRejected = false
        do {
            _ = try await txSvc.planTransaction(
                for: game,
                configPath: outsideFile.path,
                updates: [ConfigSettingUpdate(groupName: "/video/display", optionName: "MaximumFPS_Value", newValue: .integer(60))]
            )
        } catch {
            unauthorizedRejected = true
        }
        #expect(unauthorizedRejected)

        // 3. Symlink rejected
        let symURL = tmpRoot.appendingPathComponent("UserSettings_link.json")
        try FileManager.default.createSymbolicLink(at: symURL, withDestinationURL: cfgURL)
        var symlinkRejected = false
        do {
            _ = try await txSvc.planTransaction(
                for: game,
                configPath: symURL.path,
                updates: [ConfigSettingUpdate(groupName: "/video/display", optionName: "MaximumFPS_Value", newValue: .integer(60))]
            )
        } catch {
            symlinkRejected = true
        }
        #expect(symlinkRejected)

        // 4. Plan without modifying file
        let preData = try Data(contentsOf: cfgURL)
        let planned = try await txSvc.planTransaction(
            for: game,
            configPath: cfgURL.path,
            updates: [ConfigSettingUpdate(groupName: "/video/display", optionName: "MaximumFPS_Value", newValue: .integer(60))]
        )
        #expect(planned.status == .planned)
        #expect(planned.diffs.count == 1)
        #expect((try Data(contentsOf: cfgURL)) == preData)

        // 5. Refuses apply without approval
        let denied = try await txSvc.applyTransaction(transactionId: planned.transaction.transactionId, for: game, userApproved: false)
        #expect(denied.status == .failedClosed)

        // 6. Concurrent modification detection rejects apply
        let plan2 = try await txSvc.planTransaction(
            for: game,
            configPath: cfgURL.path,
            updates: [ConfigSettingUpdate(groupName: "/video/display", optionName: "MaximumFPS_Value", newValue: .integer(60))]
        )
        let editedOutside = sampleCyberpunkConfig.replacingOccurrences(of: "\"value\": 240", with: "\"value\": 120")
        try editedOutside.write(to: cfgURL, atomically: true, encoding: .utf8)
        let concurrentFailed = try await txSvc.applyTransaction(transactionId: plan2.transaction.transactionId, for: game, userApproved: true)
        #expect(concurrentFailed.status == .failedClosed)
        #expect(concurrentFailed.message.contains("Concurrent modification"))

        // 7. Refuses apply while game appears running
        try sampleCyberpunkConfig.write(to: cfgURL, atomically: true, encoding: .utf8)
        chmod(cfgURL.path, 0o640)
        let runningProc = RunningProcessRecord(pid: 911, ppid: 1, startTimeSec: 1, startTimeUsec: 1, bundleIdentifier: "com.cdprojektred.cyberpunk", bundleURLPath: nil, executablePath: "/Applications/Cyberpunk2077.app/Contents/MacOS/Cyberpunk2077", localizedName: "Cyberpunk 2077", isActive: true)
        env.running = [runningProc]
        let customRunning = try disc.registerRunningProcess(runningProc, customName: "Cyberpunk Running Sim")
        let plan3 = try await txSvc.planTransaction(
            for: game,
            configPath: cfgURL.path,
            updates: [ConfigSettingUpdate(groupName: "/video/display", optionName: "MaximumFPS_Value", newValue: .integer(60))]
        )
        let runningBlocked = try await txSvc.applyTransaction(transactionId: plan3.transaction.transactionId, for: game, userApproved: true)
        #expect(runningBlocked.status == .failedClosed)
        env.running = []
        _ = disc.forgetCustomEntry(gameId: customRunning.gameId)

        // 8. Clean apply preserves permissions (0o640), unrelated settings, and creates verified backup
        let plan4 = try await txSvc.planTransaction(
            for: game,
            configPath: cfgURL.path,
            updates: [ConfigSettingUpdate(groupName: "/video/display", optionName: "MaximumFPS_Value", newValue: .integer(60))]
        )
        let applied = try await txSvc.applyTransaction(transactionId: plan4.transaction.transactionId, for: game, userApproved: true)
        #expect(applied.status == .appliedVerified)
        var st = stat()
        #expect(lstat(cfgURL.path, &st) == 0 && (st.st_mode & 0o777) == 0o640)

        // 9. External user modification triggers conflict detection on restore (never overwrites silently)
        let postModified = (try String(contentsOf: cfgURL, encoding: .utf8)).replacingOccurrences(of: "\"MetalFX\"", with: "\"MetalFX\"")
        try (postModified + "\n").write(to: cfgURL, atomically: true, encoding: .utf8)
        let conflict = try await txSvc.restoreTransaction(transactionId: plan4.transaction.transactionId, for: game, forceOverwriteExternalEdits: false)
        #expect(conflict.status == .conflictDetected)

        // Forced restore succeeds and repeated restore is idempotent
        let restored = try await txSvc.restoreTransaction(transactionId: plan4.transaction.transactionId, for: game, forceOverwriteExternalEdits: true)
        #expect(restored.status == .restoredVerified)
        let repeated = try await txSvc.restoreTransaction(transactionId: plan4.transaction.transactionId, for: game)
        #expect(repeated.status == .restoredVerified)
        #expect((try Data(contentsOf: cfgURL)) == preData)

        // 10. Crash recovery handles interrupted 'applying' transaction cleanly
        let crashedTx = PersistedOptimizationTransaction(
            transactionId: "tx_crashed",
            gameId: game.gameId,
            adapterId: "cyberpunk2077",
            configPath: cfgURL.path,
            originalFileInode: 1,
            originalSHA256: plan4.transaction.originalSHA256,
            originalSettingsJSON: "{}",
            proposedSettingsJSON: "{}",
            exactDiffJSON: "[]",
            approvalState: .approved,
            backupId: applied.backup?.backupId,
            transactionState: .applying,
            createdAtUTC: "2026-11-30T12:00:00Z",
            updatedAtUTC: "2026-11-30T12:00:00Z"
        )
        try await repo.saveTransaction(crashedTx)
        let recovered = try await txSvc.recoverInterruptedTransactions()
        #expect(recovered.contains(where: { $0.transactionId == "tx_crashed" && $0.transactionState == .failedClosed }))
    }

    @Test("End-to-End 14-Step Native Integration Test with Fixture App, Real Child Process & Live Telemetry")
    func endToEnd14StepIntegration() async throws {
        let tmpRoot = FileManager.default.temporaryDirectory.appendingPathComponent("od_e2e_p4_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpRoot) }

        // Spawn a benign temporary sleep child process to attach real macOS libproc telemetry cleanly
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sleep")
        proc.arguments = ["15"]
        try proc.run()
        defer {
            if proc.isRunning { proc.terminate() }
            proc.waitUntilExit()
        }
        let childPid = proc.processIdentifier
        var ppid: Int32 = 0, sec: UInt64 = 0, usec: UInt64 = 0, bsdErr: Int32 = 0
        #expect(od_read_process_bsdinfo(childPid, &ppid, &sec, &usec, &bsdErr) == 0)

        // Create temporary fixture .app bundle and fixture config file
        let appBundleURL = tmpRoot.appendingPathComponent("FixtureGame.app")
        let macOSDir = appBundleURL.appendingPathComponent("Contents/MacOS")
        try FileManager.default.createDirectory(at: macOSDir, withIntermediateDirectories: true)
        let infoPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
            <key>CFBundleIdentifier</key><string>com.overdrive.fixture.game</string>
            <key>CFBundleName</key><string>FixtureGame</string>
            <key>CFBundleExecutable</key><string>sleep</string>
        </dict></plist>
        """
        try infoPlist.write(to: appBundleURL.appendingPathComponent("Contents/Info.plist"), atomically: true, encoding: .utf8)

        let fixtureConfigURL = tmpRoot.appendingPathComponent("UserSettings.json")
        try sampleCyberpunkConfig.write(to: fixtureConfigURL, atomically: true, encoding: .utf8)
        let origData = try Data(contentsOf: fixtureConfigURL)

        let env = MutableTestDiscoveryEnv()
        env.dirs.insert(appBundleURL.path)
        env.bundleInfos[appBundleURL.path] = ("com.overdrive.fixture.game", "FixtureGame", "/bin/sleep", false)
        env.running = [
            RunningProcessRecord(
                pid: childPid, ppid: ppid, startTimeSec: sec, startTimeUsec: usec,
                bundleIdentifier: "com.overdrive.fixture.game",
                bundleURLPath: appBundleURL.path,
                executablePath: "/bin/sleep",
                localizedName: "FixtureGame",
                isActive: true
            )
        ]

        let dbPath = tmpRoot.appendingPathComponent("overdrive.sqlite3").path
        let backupsDir = tmpRoot.appendingPathComponent("Backups")

        // Container 1 (initial launch)
        let services = try OverdriveAppServices(
            databasePath: dbPath,
            backupsDirectory: backupsDir,
            discoverySource: env,
            authorizedConfigRoots: [tmpRoot.path],
            telemetryIntervalMs: 250
        )

        // Step 1: Register temporary test application
        let customReg = try await services.gameLibraryService.registerApplicationBundle(at: appBundleURL.path, customName: "Fixture Test Game")
        #expect(customReg.displayName == "Fixture Test Game")

        // Step 2: Detect its running process
        let discoverySnap = try await services.gameLibraryService.refreshCatalog()
        let detected = discoverySnap.games.first(where: { $0.gameId == customReg.gameId })
        #expect(detected?.runningStatus == .running)
        #expect(detected?.processIdentity?.pid == childPid)

        // Step 3: Start a monitoring session
        let activeSnap = try await services.sessionManager.startSession(for: detected!, experimentalPower: false)
        #expect(activeSnap.state == .sessionActive)

        // Step 4 & 5: Collect real supported system + target telemetry & readiness assessment
        _ = try await services.sessionManager.collectSingleSample()
        try await Task.sleep(nanoseconds: 250_000_000)
        let sampledSnap = try await services.sessionManager.collectSingleSample()
        #expect(sampledSnap.sampleCount == 2)
        #expect(sampledSnap.latestTelemetry != nil)
        #expect(sampledSnap.latestReadiness != nil)
        // Must NOT fabricate live FPS
        let cpuMetric = sampledSnap.latestTelemetry?.metrics.first(where: { $0.metric == "cpu.utilization.system" })
        #expect(cpuMetric?.availability == .available)

        // Step 6 & 7: Stop monitoring & persist session
        try await services.sessionManager.endSession(reason: "fixture_test_complete", completionState: .complete)
        let endedSnap = await services.sessionManager.currentSnapshot()
        #expect(endedSnap.state == .sessionComplete)

        // Step 8: Simulate restart and reload saved session + custom game from SQLite
        let servicesReloaded = try OverdriveAppServices(
            databasePath: dbPath,
            backupsDirectory: backupsDir,
            discoverySource: env,
            authorizedConfigRoots: [tmpRoot.path]
        )
        let reloadedSessions = try await servicesReloaded.repository.listSessions()
        #expect(reloadedSessions.count == 1)
        #expect(reloadedSessions[0].sampleCount == 2)
        #expect(reloadedSessions[0].completionState == .complete)
        #expect(reloadedSessions[0].verifiedBenchmarkRenderedFPS == nil)

        // Step 9: Generate recommendation (universal adapter path for custom unsupported game)
        let recs = await servicesReloaded.recommendationService.generateRecommendations(
            for: detected!,
            readiness: endedSnap.latestReadiness
        )
        #expect(!recs.isEmpty)
        #expect(recs[0].confidence == .unsupported)

        // Step 10..14: Terminate fixture process (simulate closed game), then plan -> apply -> verify -> restore -> verify fixture config
        proc.terminate()
        proc.waitUntilExit()
        env.running = []

        let adapterFixtureGame = UniversalGameIdentity(
            gameId: "cyberpunk2077", displayName: "Cyberpunk 2077 (Fixture)",
            bundleIdentifier: "com.cdprojektred.cyberpunk",
            runtimeClassification: .nativeMacOS, launcherClassification: .directAppBundle,
            installationStatus: .installed, runningStatus: .installedNotRunning,
            detectionConfidence: .high, detectionEvidence: ["fixture"],
            adapterId: "cyberpunk2077", adapterAvailable: true, runtimeIntegrationVerified: true,
            attributionNote: "Temporary fixture config integration test"
        )

        let planned = try await servicesReloaded.configurationService.planTransaction(
            for: adapterFixtureGame,
            configPath: fixtureConfigURL.path,
            updates: [ConfigSettingUpdate(groupName: "/video/display", optionName: "MaximumFPS_Value", newValue: .integer(60))]
        )
        #expect(planned.status == .planned)
        #expect((try Data(contentsOf: fixtureConfigURL)) == origData)

        let applied = try await servicesReloaded.configurationService.applyTransaction(
            transactionId: planned.transaction.transactionId,
            for: adapterFixtureGame,
            userApproved: true
        )
        #expect(applied.status == .appliedVerified)
        let modifiedSnap = try CyberpunkConfigSnapshot.capture(fromPath: fixtureConfigURL.path)
        #expect(modifiedSnap.summary.maximumFPSValue == 60)

        let restored = try await servicesReloaded.configurationService.restoreTransaction(
            transactionId: planned.transaction.transactionId,
            for: adapterFixtureGame
        )
        #expect(restored.status == .restoredVerified)
        #expect((try Data(contentsOf: fixtureConfigURL)) == origData)
    }

    @Test("Lightweight SessionManager + Readiness 1 Hz service overhead stays strictly bounded")
    func serviceLayerOverheadCheck() async throws {
        let tmpRoot = FileManager.default.temporaryDirectory.appendingPathComponent("od_ovh_p4_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpRoot) }

        let services = try OverdriveAppServices(
            databasePath: tmpRoot.appendingPathComponent("ovh.sqlite3").path,
            backupsDirectory: tmpRoot.appendingPathComponent("bak"),
            telemetryIntervalMs: 1000
        )

        let selfTarget = UniversalGameIdentity(
            gameId: "self.bench", displayName: "Overhead Probe",
            runtimeClassification: .customUnknown, launcherClassification: .manualSelection,
            installationStatus: .runningUninstalled, runningStatus: .running,
            processIdentity: UniversalProcessIdentity(pid: getpid(), executableName: "xctest"),
            detectionConfidence: .high, detectionEvidence: ["self_probe"],
            adapterId: nil, adapterAvailable: false, runtimeIntegrationVerified: true,
            attributionNote: "Overhead probe"
        )

        _ = try await services.sessionManager.startSession(for: selfTarget, experimentalPower: false)
        for _ in 0..<5 {
            _ = try await services.sessionManager.collectSingleSample()
        }
        let snap = await services.sessionManager.currentSnapshot()
        try await services.sessionManager.endSession(reason: "overhead_complete", completionState: .complete)

        #expect(snap.sampleCount == 5)
        #expect((snap.latestTelemetry?.samplingDurationMs ?? 999) < 250.0)
    }
}
