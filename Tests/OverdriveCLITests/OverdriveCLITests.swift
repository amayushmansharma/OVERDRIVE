import Testing
import Foundation
@testable import OverdriveCLI
@testable import OverdriveCore
@testable import OverdriveBenchmark

@Suite("OverdriveCLI Tests")
struct OverdriveCLITests {
    private func findOverdriveBinary() -> URL? {
        // Locate debug or release binary relative to #filePath
        let pkgRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let debugBin = pkgRoot.appendingPathComponent(".build/debug/overdrive")
        if FileManager.default.isExecutableFile(atPath: debugBin.path) { return debugBin }
        let releaseBin = pkgRoot.appendingPathComponent(".build/release/overdrive")
        if FileManager.default.isExecutableFile(atPath: releaseBin.path) { return releaseBin }
        return nil
    }

    private func runCLI(_ args: [String]) throws -> (status: Int32, stdout: String, stderr: String) {
        guard let bin = findOverdriveBinary() else {
            throw OverdriveError.unsupportedCapability("overdrive binary not found")
        }
        let proc = Process()
        proc.executableURL = bin
        proc.arguments = args
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        try proc.run()
        proc.waitUntilExit()
        let outStr = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let errStr = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return (proc.terminationStatus, outStr, errStr)
    }

    @Test("Argument parser validates flags, bounds, and conflicting options")
    func argumentValidation() throws {
        #expect(throws: OverdriveError.self) { try CLIArgumentParser.parse(["overdrive", "unknown"]) }
        #expect(throws: OverdriveError.self) { try CLIArgumentParser.parse(["overdrive", "telemetry", "--interval-ms", "10"]) }
        #expect(throws: OverdriveError.self) { try CLIArgumentParser.parse(["overdrive", "telemetry", "--samples", "0"]) }
        #expect(throws: OverdriveError.self) { try CLIArgumentParser.parse(["overdrive", "telemetry", "--samples", "5", "--duration", "5"]) }
        #expect(throws: OverdriveError.self) { try CLIArgumentParser.parse(["overdrive", "bench", "parse"]) }
        #expect(throws: OverdriveError.self) { try CLIArgumentParser.parse(["overdrive", "bench", "compare", "--baseline", "/a"]) }
        let ok = try CLIArgumentParser.parse(["overdrive", "telemetry", "--samples", "2", "--format", "jsonl"])
        if case .telemetry(let iv, let s, _, _, let fmt, _, _, _) = ok {
            #expect(iv == 1000 && s == 2 && fmt == .jsonl)
        } else {
            Issue.record("Unexpected parsed command")
        }
    }

    @Test("Real CLI executable runs --help, --version, doctor, capabilities, and error exit codes")
    func realExecutableIntegration() throws {
        let helpRes = try runCLI(["--help"])
        #expect(helpRes.status == 0)
        #expect(helpRes.stdout.contains("OVERDRIVE"))

        let verRes = try runCLI(["--version"])
        #expect(verRes.status == 0)
        #expect(verRes.stdout.contains(OverdriveVersion.version))

        let docRes = try runCLI(["doctor", "--format", "json"])
        #expect(docRes.status == 0)
        #expect(docRes.stderr.isEmpty)
        let docJSON = try StrictJSONParser.parse(docRes.stdout)
        guard case .object(let dObj) = docJSON else { Issue.record("doctor JSON not object"); return }
        #expect(dObj["overdrive_version"] != nil)
        if case .object(let hostObj) = dObj["host"] {
            #expect(hostObj["os_build"] != nil)
        } else {
            Issue.record("doctor host missing")
        }

        let capRes = try runCLI(["capabilities", "--format", "json"])
        #expect(capRes.status == 0)
        #expect(capRes.stdout.contains("fps.live"))

        let badRes = try runCLI(["telemetry", "--interval-ms", "50"])
        #expect(badRes.status == 2)
        #expect(badRes.stdout.isEmpty)
        #expect(badRes.stderr.contains("invalid_argument"))

        let missingBench = try runCLI(["bench", "parse", "--directory", "/nonexistent_overdrive_dir"])
        #expect(missingBench.status == 5)
    }

    @Test("Real CLI executable runs finite telemetry JSONL and outputs valid JSON lines")
    func realTelemetryJSONL() throws {
        let res = try runCLI(["telemetry", "--interval-ms", "250", "--samples", "2", "--format", "jsonl"])
        #expect(res.status == 0)
        let lines = res.stdout.split(separator: "\n").map(String.init)
        #expect(lines.count == 2)
        for line in lines {
            let parsed = try StrictJSONParser.parse(line)
            guard case .object(let obj) = parsed else { Issue.record("JSONL line not object"); return }
            #expect(obj["schema_version"] != nil)
        }
    }

    @Test("Real CLI executable handles SIGINT cleanly with exit code 130")
    func realCLISIGINTCancellation() throws {
        guard let bin = findOverdriveBinary() else {
            Issue.record("overdrive binary not found")
            return
        }
        let proc = Process()
        proc.executableURL = bin
        proc.arguments = ["telemetry", "--interval-ms", "250", "--samples", "200", "--format", "jsonl"]
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        try proc.run()
        // Wait for at least 1 byte of telemetry output so DispatchSource SIGINT handler is guaranteed installed
        _ = outPipe.fileHandleForReading.availableData
        kill(proc.processIdentifier, SIGINT)
        proc.waitUntilExit()
        #expect(proc.terminationStatus == OverdriveExitCode.interrupted.rawValue)
    }
}
