import Testing
import Foundation
@testable import OverdriveGames

private struct MockAppEnv: ApplicationEnvironmentSource {
    let apps: [RunningProcessRecord]
    let installed: [String: String]

    func runningApplications() -> [RunningProcessRecord] { apps }
    func installedApplicationPath(bundleIdentifier: String) -> String? { installed[bundleIdentifier] }
}

@Suite("OverdriveGames Tests")
struct OverdriveGamesTests {
    @Test("Exact bundle ID + executable match classifies game as running with high confidence")
    func exactMatchRunning() {
        let env = MockAppEnv(
            apps: [
                RunningProcessRecord(
                    pid: 4242, ppid: 1, startTimeSec: 1700000000,
                    bundleIdentifier: "com.cdprojektred.cyberpunk",
                    bundleURLPath: "/Applications/Cyberpunk2077.app",
                    executablePath: "/Applications/Cyberpunk2077.app/Contents/MacOS/Cyberpunk2077",
                    localizedName: "Cyberpunk 2077",
                    isActive: true
                )
            ],
            installed: ["com.cdprojektred.cyberpunk": "/Applications/Cyberpunk2077.app"]
        )
        let detector = GameDetector(source: env)
        let res = detector.detectAll()
        #expect(res.count == 1)
        #expect(res[0].status == .running)
        #expect(res[0].confidence == .high)
        #expect(res[0].pid == 4242)
    }

    @Test("Name-similar process without verified bundle ID is marked identity_uncertain, not running")
    func falsePositiveRejected() {
        let env = MockAppEnv(
            apps: [
                RunningProcessRecord(
                    pid: 9999, ppid: 1, startTimeSec: 1700000100,
                    bundleIdentifier: "com.example.fake",
                    bundleURLPath: nil,
                    executablePath: "/tmp/Cyberpunk2077_fake",
                    localizedName: "Cyberpunk 2077 Helper",
                    isActive: false
                )
            ],
            installed: [:]
        )
        let detector = GameDetector(source: env)
        let res = detector.detectAll()
        #expect(res[0].status == .identityUncertain)
        #expect(res[0].confidence == .low)
    }

    @Test("Installed bundle without running process reports installed_not_running")
    func installedButNotRunning() {
        let env = MockAppEnv(
            apps: [
                RunningProcessRecord(
                    pid: 100, ppid: 1, startTimeSec: 1700000000,
                    bundleIdentifier: "com.valvesoftware.steam",
                    bundleURLPath: "/Applications/Steam.app",
                    executablePath: "/Applications/Steam.app/Contents/MacOS/steam_osx",
                    localizedName: "Steam",
                    isActive: false
                )
            ],
            installed: ["com.cdprojektred.cyberpunk": "/Applications/Cyberpunk2077.app"]
        )
        let detector = GameDetector(source: env)
        let res = detector.detectAll()
        #expect(res[0].status == .installedNotRunning)
        #expect(res[0].pid == nil)
    }

    @Test("Multiple matching processes yield identity_uncertain")
    func multipleProcessesAmbiguous() {
        let rec1 = RunningProcessRecord(pid: 10, ppid: 1, startTimeSec: 1, bundleIdentifier: "com.cdprojektred.cyberpunk", bundleURLPath: nil, executablePath: "/Applications/Cyberpunk2077.app/Contents/MacOS/Cyberpunk2077", localizedName: "Cyberpunk 2077", isActive: true)
        let rec2 = RunningProcessRecord(pid: 11, ppid: 10, startTimeSec: 2, bundleIdentifier: "com.cdprojektred.cyberpunk", bundleURLPath: nil, executablePath: "/Applications/Cyberpunk2077.app/Contents/MacOS/Cyberpunk2077", localizedName: "Cyberpunk 2077", isActive: false)
        let detector = GameDetector(source: MockAppEnv(apps: [rec1, rec2], installed: [:]))
        #expect(detector.detectAll()[0].status == .identityUncertain)
    }

    @Test("Same-second microsecond startTimeUsec change flags PID reuse as identity_uncertain")
    func sameSecondMicrosecondPIDReuse() {
        final class MutableMockAppEnv: ApplicationEnvironmentSource, @unchecked Sendable {
            var apps: [RunningProcessRecord] = []
            func runningApplications() -> [RunningProcessRecord] { apps }
            func installedApplicationPath(bundleIdentifier: String) -> String? { nil }
        }
        let env = MutableMockAppEnv()
        let detector = GameDetector(source: env)
        let r1 = RunningProcessRecord(
            pid: 4242, ppid: 1, startTimeSec: 1700000500, startTimeUsec: 111,
            bundleIdentifier: "com.cdprojektred.cyberpunk",
            bundleURLPath: "/Applications/Cyberpunk2077.app",
            executablePath: "/Applications/Cyberpunk2077.app/Contents/MacOS/Cyberpunk2077",
            localizedName: "Cyberpunk 2077",
            isActive: true
        )
        let r2 = RunningProcessRecord(
            pid: 4242, ppid: 1, startTimeSec: 1700000500, startTimeUsec: 999,
            bundleIdentifier: "com.cdprojektred.cyberpunk",
            bundleURLPath: "/Applications/Cyberpunk2077.app",
            executablePath: "/Applications/Cyberpunk2077.app/Contents/MacOS/Cyberpunk2077",
            localizedName: "Cyberpunk 2077",
            isActive: true
        )
        env.apps = [r1]
        let first = detector.detectAll()[0]
        #expect(first.status == .running)
        #expect(first.startTimeUsec == 111)
        env.apps = [r2]
        let second = detector.detectAll()[0]
        #expect(second.status == .identityUncertain)
        #expect(second.confidence == .low)
        #expect(second.note.contains("PID reuse"))
    }
}
