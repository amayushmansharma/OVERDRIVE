import Foundation
import Testing
@testable import OverdriveGames

private struct MockUniversalEnv: UniversalDiscoveryEnvironmentSource {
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
    func fileExists(_ path: String) -> Bool { files[path] != nil }
    func directoryExists(_ path: String) -> Bool { dirs.contains(path) }
    func readSmallUTF8File(_ path: String, maxBytes: Int) -> String? { files[path] }
    func shallowDirectoryNames(in directory: String) -> [String] { subdirs[directory] ?? [] }
    func readBundleInfo(_ appPath: String) -> (bundleId: String?, displayName: String?, executablePath: String?, isMAS: Bool) {
        bundleInfos[appPath] ?? (nil, nil, nil, false)
    }
}

@Suite("UniversalGameDiscovery Tests")
struct UniversalGameDiscoveryTests {
    @Test("Valve VDF and ACF parsers extract library folders and installed Steam titles")
    func steamManifestParsing() {
        let vdf = """
        "libraryfolders"
        {
            "0"
            {
                "path"      "/Users/tester/Library/Application Support/Steam"
            }
            "1"
            {
                "path"      "/Volumes/GamesSSD/SteamLibrary"
            }
        }
        """
        let libs = ValveVDFParser.parseSteamLibraryPaths(vdfContent: vdf)
        #expect(libs.count == 2)
        #expect(libs[1] == "/Volumes/GamesSSD/SteamLibrary")

        let acf = """
        "AppState"
        {
            "appid"     "367520"
            "name"      "Hollow Knight"
            "installdir" "Hollow Knight"
        }
        """
        let app = ValveVDFParser.parseAppManifest(acfContent: acf, libraryRootPath: libs[1])
        #expect(app?.appId == "367520")
        #expect(app?.name == "Hollow Knight")
        #expect(app?.installPath == "/Volumes/GamesSSD/SteamLibrary/steamapps/common/Hollow Knight")
    }

    @Test("Discovers Wine/CrossOver/Whisky and Emulators as ambiguous without mistaking host launcher for verified game")
    func multiRuntimeAndAmbiguityHandling() {
        let home = URL(fileURLWithPath: "/Users/tester")
        let env = MockUniversalEnv(
            running: [
                RunningProcessRecord(
                    pid: 500, ppid: 1, startTimeSec: 100, startTimeUsec: 1,
                    bundleIdentifier: "com.valvesoftware.steam",
                    bundleURLPath: "/Applications/Steam.app",
                    executablePath: "/Applications/Steam.app/Contents/MacOS/steam_osx",
                    localizedName: "Steam", isActive: false
                ),
                RunningProcessRecord(
                    pid: 600, ppid: 1, startTimeSec: 200, startTimeUsec: 2,
                    bundleIdentifier: "com.codeweavers.CrossOver",
                    bundleURLPath: "/Applications/CrossOver.app",
                    executablePath: "/Applications/CrossOver.app/Contents/MacOS/CrossOver",
                    localizedName: "CrossOver", isActive: true
                ),
                RunningProcessRecord(
                    pid: 601, ppid: 600, startTimeSec: 201, startTimeUsec: 3,
                    bundleIdentifier: nil, bundleURLPath: nil,
                    executablePath: "/Users/tester/Library/Application Support/CrossOver/wine64-preloader",
                    localizedName: "wine64-preloader", isActive: false
                ),
                RunningProcessRecord(
                    pid: 700, ppid: 1, startTimeSec: 300, startTimeUsec: 4,
                    bundleIdentifier: "net.rpcs3.rpcs3",
                    bundleURLPath: "/Applications/RPCS3.app",
                    executablePath: "/Applications/RPCS3.app/Contents/MacOS/rpcs3",
                    localizedName: "RPCS3", isActive: false
                )
            ],
            installedByBundle: ["net.rpcs3.rpcs3": "/Applications/RPCS3.app"],
            appsInDir: ["/Applications": ["/Applications/ResidentEvil.app"]],
            files: ["/Applications/ResidentEvil.app/Contents/_MASReceipt/receipt": "mas"],
            dirs: [
                "/Applications/RPCS3.app",
                "/Applications/ResidentEvil.app",
                "/Users/tester/Library/Application Support/CrossOver/Bottles",
                "/Users/tester/Library/Application Support/CrossOver/Bottles/Win11Bottle"
            ],
            subdirs: ["/Users/tester/Library/Application Support/CrossOver/Bottles": ["Win11Bottle"]],
            bundleInfos: [
                "/Applications/ResidentEvil.app": ("jp.co.capcom.re4", "Resident Evil 4", "/Applications/ResidentEvil.app/Contents/MacOS/RE4", true)
            ]
        )

        let svc = UniversalGameDiscoveryService(source: env, homeDirectory: home)
        let snap = svc.discoverAll()

        #expect(snap.translationBottles.count == 1)
        #expect(snap.games.contains(where: { $0.gameId == "mas.jp.co.capcom.re4" && $0.runtimeClassification == .macAppStore }))

        let crossover = snap.games.first(where: { $0.gameId == "runtime.crossover" })
        #expect(crossover != nil)
        #expect(crossover?.runningStatus == .identityUncertain)
        #expect(crossover?.runtimeIntegrationVerified == false)
        #expect(crossover?.associatedProcessGroup.contains(where: { $0.pid == 601 }) == true)

        let rpcs3 = snap.games.first(where: { $0.gameId == "emulator.rpcs3" })
        #expect(rpcs3 != nil)
        #expect(rpcs3?.runtimeClassification == .emulator)
        #expect(rpcs3?.runningStatus == .identityUncertain)
        #expect(!snap.ambiguityNotices.isEmpty)
    }

    @Test("Manual game registration, renaming, forgetting, and PID reuse detection work independently of Cyberpunk")
    func manualRegistrationAndLifecycle() throws {
        let appPath = "/Applications/MyIndieGame.app"
        let exePath = "/Applications/MyIndieGame.app/Contents/MacOS/MyIndieGame"
        var currentProcesses = [
            RunningProcessRecord(
                pid: 8001, ppid: 1, startTimeSec: 1000, startTimeUsec: 500,
                bundleIdentifier: "com.indie.mygame", bundleURLPath: appPath,
                executablePath: exePath, localizedName: "MyIndieGame", isActive: true
            )
        ]

        final class MutableEnv: UniversalDiscoveryEnvironmentSource, @unchecked Sendable {
            var procs: [RunningProcessRecord] = []
            var dirs: Set<String> = ["/Applications/MyIndieGame.app"]
            func runningProcesses() -> [RunningProcessRecord] { procs }
            func installedApplicationPath(bundleIdentifier: String) -> String? { nil }
            func shallowAppBundles(in directory: String) -> [String] { [] }
            func fileExists(_ path: String) -> Bool { false }
            func directoryExists(_ path: String) -> Bool { dirs.contains(path) }
            func readSmallUTF8File(_ path: String, maxBytes: Int) -> String? { nil }
            func shallowDirectoryNames(in directory: String) -> [String] { [] }
            func readBundleInfo(_ appPath: String) -> (bundleId: String?, displayName: String?, executablePath: String?, isMAS: Bool) {
                ("com.indie.mygame", "Indie Game", "/Applications/MyIndieGame.app/Contents/MacOS/MyIndieGame", false)
            }
        }

        let env = MutableEnv()
        env.procs = currentProcesses
        let svc = UniversalGameDiscoveryService(source: env, verifiedDefinitions: [])

        let reg = try svc.registerApplicationBundle(at: appPath, customName: nil)
        #expect(reg.displayName == "Indie Game")

        let renamed = try svc.renameCustomEntry(gameId: reg.gameId, newName: "My Renamed Indie Game")
        #expect(renamed.displayName == "My Renamed Indie Game")

        let s1 = svc.discoverAll()
        let g1 = s1.games.first(where: { $0.gameId == reg.gameId })
        #expect(g1?.runningStatus == .running)
        #expect(g1?.adapterAvailable == false)
        #expect(g1?.supportedCapabilities.universalSystemMonitoring == true)

        // Simulate same-PID reuse with changed microsecond timestamp
        currentProcesses[0] = RunningProcessRecord(
            pid: 8001, ppid: 1, startTimeSec: 1000, startTimeUsec: 999,
            bundleIdentifier: "com.indie.mygame", bundleURLPath: appPath,
            executablePath: exePath, localizedName: "MyIndieGame", isActive: true
        )
        env.procs = currentProcesses
        let s2 = svc.discoverAll()
        let g2 = s2.games.first(where: { $0.gameId == reg.gameId })
        #expect(g2?.runningStatus == .identityUncertain)

        #expect(svc.forgetCustomEntry(gameId: reg.gameId) == true)
        #expect(svc.listCustomEntries().isEmpty)
    }
}
