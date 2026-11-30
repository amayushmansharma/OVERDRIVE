import Foundation
import OverdriveCore
import OverdriveTelemetry
import OverdriveGames
import OverdriveBenchmark
import OverdrivePower

private struct DoctorReport: Codable, Sendable {
    let schemaVersion: String
    let overdriveVersion: String
    let host: HostHardwareProfile
    let experimentalPowerRequested: Bool
    let capabilities: [CapabilityDescriptor]

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case overdriveVersion = "overdrive_version"
        case host
        case experimentalPowerRequested = "experimental_power_requested"
        case capabilities
    }
}

private struct CapabilitiesReport: Codable, Sendable {
    let schemaVersion: String
    let capabilities: [CapabilityDescriptor]

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case capabilities
    }
}

private struct GamesDetectReport: Codable, Sendable {
    let schemaVersion: String
    let results: [GameDetectionResult]

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case results
    }
}

private struct BenchDiscoverReport: Codable, Sendable {
    let schemaVersion: String
    let searchDirectory: String
    let runs: [DiscoveredBenchmarkRun]

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case searchDirectory = "search_directory"
        case runs
    }
}

private struct ExperimentalPowerOptionalAdapter: OptionalTelemetryProvider {
    let providerName = "experimental_power"
    let provider: ExperimentalPowerProvider

    func sample(timestampNs: UInt64) async -> (metrics: [MetricSample], status: ProviderStatus) {
        let res = await provider.sample(timestampNs: timestampNs)
        return (res.metrics, ProviderStatus.evaluate(provider: providerName, samples: res.metrics, explicitNote: res.statusDescription))
    }
}

public enum CLIRunner {
    public static func execute(_ command: ParsedCommand) async throws {
        switch command {
        case .help:
            try CLIWriter.writeStdoutLine(CLIArgumentParser.helpText)

        case .version:
            try CLIWriter.writeStdoutLine("overdrive \(OverdriveVersion.version)")

        case .doctor(let format):
            let host = CapabilityRegistry.detectHostProfile()
            let caps = CapabilityRegistry.evaluateCapabilities(experimentalPowerEnabled: false)
            let rep = DoctorReport(
                schemaVersion: OverdriveVersion.telemetrySchemaVersion,
                overdriveVersion: OverdriveVersion.version,
                host: host,
                experimentalPowerRequested: false,
                capabilities: caps
            )
            if format == .json {
                try CLIWriter.writeStdoutLine(try SafeJSON.encodePretty(rep))
            } else {
                var lines: [String] = []
                lines.append("OVERDRIVE Doctor (\(OverdriveVersion.version))")
                lines.append("Host: \(host.modelIdentifier) | Arch: \(host.machineArch) | Cores: \(host.logicalCPUs) logical (\(host.physicalCPUs) physical)")
                lines.append("Memory: \(String(format: "%.2f", UnitConverter.bytesToMegabytes(host.physicalMemoryBytes) / 1024.0)) GB (page size \(host.pageSizeBytes) B)")
                lines.append("OS: \(host.osVersionString) (Build \(host.osBuild)) | Kernel: \(host.kernelRelease)")
                lines.append("Hardware Status: \(host.testedHardwareNote)")
                lines.append("Capabilities:")
                for c in caps {
                    let state = c.enabledInSession ? "ENABLED" : (c.availableOnHost ? "AVAILABLE" : "UNAVAILABLE/EXCLUDED")
                    let reason = c.unavailabilityReason.map { " — \($0)" } ?? ""
                    lines.append("  [\(state)] \(c.id) (\(c.interfaceType.rawValue))\(reason)")
                }
                try CLIWriter.writeStdoutLine(lines.joined(separator: "\n"))
            }

        case .capabilities(let format, let experimentalPower):
            var expRuntimeOK: Bool? = nil
            if experimentalPower {
                let p = ExperimentalPowerProvider()
                expRuntimeOK = await p.initializeIfNeeded()
                await p.shutdown()
            }
            let caps = CapabilityRegistry.evaluateCapabilities(
                experimentalPowerEnabled: experimentalPower,
                experimentalPowerRuntimeAvailable: expRuntimeOK
            )
            let rep = CapabilitiesReport(schemaVersion: OverdriveVersion.telemetrySchemaVersion, capabilities: caps)
            if format == .json {
                try CLIWriter.writeStdoutLine(try SafeJSON.encodePretty(rep))
            } else {
                for c in caps {
                    let status = c.enabledInSession ? "enabled" : (c.availableOnHost ? "available" : "unavailable")
                    let note = c.unavailabilityReason ?? c.validationScope
                    try CLIWriter.writeStdoutLine("\(c.id): \(status) [\(c.interfaceType.rawValue)] (\(note))")
                }
            }

        case .telemetry(let intervalMs, let samples, let durationSeconds, _, let format, let experimentalPower, let pid, let outputPath):
            let fileWriter = try outputPath.map { try SafeOutputFileWriter(path: $0) }
            var powerProvider: ExperimentalPowerProvider? = nil
            var optProviders: [OptionalTelemetryProvider] = []
            if experimentalPower {
                let p = ExperimentalPowerProvider()
                _ = await p.initializeIfNeeded()
                powerProvider = p
                optProviders.append(ExperimentalPowerOptionalAdapter(provider: p))
            }

            let target: ProcessSamplingTarget = pid.map { .externalPID($0) } ?? .selfProcess
            let coord = try SamplingCoordinator(
                intervalMs: intervalMs,
                target: target,
                optionalProviders: optProviders
            )

            do {
                try await coord.run(maxSamples: samples, maxDurationSeconds: durationSeconds) { snap in
                    let outLine: String
                    if format == .jsonl {
                        outLine = try SafeJSON.encodeLine(snap)
                    } else {
                        outLine = formatTelemetryText(snap)
                    }
                    try CLIWriter.writeStdoutLine(outLine)
                    if let fw = fileWriter {
                        try fw.writeLine(outLine)
                    }
                }
            } catch {
                if let p = powerProvider { await p.shutdown() }
                throw error
            }
            if let p = powerProvider { await p.shutdown() }

        case .gamesDetect(let format):
            let detector = GameDetector()
            let results = detector.detectAll()
            let rep = GamesDetectReport(schemaVersion: OverdriveVersion.telemetrySchemaVersion, results: results)
            if format == .json {
                try CLIWriter.writeStdoutLine(try SafeJSON.encodePretty(rep))
            } else {
                for r in results {
                    let pidStr = r.pid.map { "pid=\($0)" } ?? "pid=none"
                    try CLIWriter.writeStdoutLine("\(r.displayName) [\(r.gameId)]: \(r.status.rawValue) (\(pidStr), confidence=\(r.confidence.rawValue)) — \(r.note)")
                }
            }

        case .benchDiscover(let dir, let format):
            let url = dir.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? BenchmarkDiscovery.defaultCyberpunkResultsURL()
            let runs = try BenchmarkDiscovery.discoverRuns(in: url)
            let rep = BenchDiscoverReport(schemaVersion: OverdriveVersion.benchmarkSchemaVersion, searchDirectory: url.path, runs: runs)
            if format == .json {
                try CLIWriter.writeStdoutLine(try SafeJSON.encodePretty(rep))
            } else {
                if runs.isEmpty {
                    try CLIWriter.writeStdoutLine("No benchmark runs discovered in \(url.path)")
                } else {
                    for run in runs {
                        try CLIWriter.writeStdoutLine("\(run.directoryName) [csv=\(run.hasFramesCSV), summary=\(run.hasSummaryJSON)]")
                    }
                }
            }

        case .benchParse(let dir, let framesPath, let summaryPath, let allowStandalone, let format):
            let report: BenchmarkAnalysisReport
            if let d = dir {
                report = try BenchmarkAnalyzer.analyzeDirectory(d, allowStandalone: allowStandalone)
            } else if let f = framesPath {
                report = try BenchmarkAnalyzer.analyzeFiles(framesCSVPath: f, summaryJSONPath: summaryPath, allowStandalone: allowStandalone)
            } else {
                throw OverdriveError.invalidArgument("Missing benchmark input")
            }

            if format == .json {
                try CLIWriter.writeStdoutLine(try SafeJSON.encodePretty(report))
            } else {
                let s = report.frameStats
                var lines: [String] = []
                lines.append("Benchmark Analysis (\(report.gameId)) — Status: \(report.completenessStatus.rawValue)")
                let presStr = s.presentationFrameCount.map(String.init) ?? "unverified"
                let genStr = s.generatedFrameCount.map(String.init) ?? "unverified"
                let presFPSStr = s.presentationAverageFPS.map { String(format: "%.2f", $0) } ?? "unverified"
                lines.append(String(format: "Frames: recorded=%d rendered=%d generated=%@ presentation=%@ | FG=%@ | Duration: %.3f s",
                                    s.recordedFrameCount, s.renderedFrameCount, genStr, presStr, s.frameGenerationStatus.rawValue, s.totalDurationSeconds))
                lines.append(String(format: "FPS: rendered_avg=%.2f presentation_avg=%@", s.renderedAverageFPS, presFPSStr))
                lines.append(String(format: "Frame Times (ms): min=%.2f median=%.2f p95=%.2f p99=%.2f p99.9=%.2f max=%.2f stddev=%.2f",
                                    s.minFrameTimeMs, s.medianFrameTimeMs, s.p95FrameTimeMs, s.p99FrameTimeMs, s.p999FrameTimeMs, s.maxFrameTimeMs, s.populationStdDevMs))
                lines.append(String(format: "Low FPS: slowest_1pct_mean=%.2f reciprocal_p99=%.2f | slowest_0.1pct_mean=%.2f (sufficient=%@)",
                                    s.onePctLowFPSSlowest1PctMean, s.onePctLowFPSReciprocalP99, s.pointOnePctLowFPSSlowest01PctMean, s.sufficientFor01PctLow ? "yes" : "no"))
                if let meta = report.summaryMetadata {
                    lines.append(String(format: "Game Summary: version=%@ res=%dx%d avgFPS=%.2f minFPS=%.2f maxFPS=%.2f",
                                        meta.gameVersion ?? "unknown", meta.renderWidth ?? 0, meta.renderHeight ?? 0,
                                        meta.gameReportedAverageFPS, meta.gameReportedMinFPS, meta.gameReportedMaxFPS))
                }
                try CLIWriter.writeStdoutLine(lines.joined(separator: "\n"))
            }

        case .benchCompare(let basePath, let candPath, let category, let format):
            let base = try BenchmarkAnalyzer.analyzeDirectory(basePath)
            let cand = try BenchmarkAnalyzer.analyzeDirectory(candPath)
            let cmp = try BenchmarkComparator.compare(baseline: base, candidate: cand, category: category)
            if format == .json {
                try CLIWriter.writeStdoutLine(try SafeJSON.encodePretty(cmp))
            } else {
                var lines: [String] = []
                lines.append("Benchmark Comparison — Category: \(cmp.category.rawValue) | Comparability: \(cmp.comparability.rawValue)")
                for w in cmp.warnings {
                    lines.append("  Warning: \(w)")
                }
                for d in cmp.deltas {
                    let absStr = d.absoluteDelta.map { String(format: "%+.3f", $0) } ?? "N/A"
                    let relStr = d.relativeDeltaPercent.map { String(format: "%+.2f%%", $0) } ?? "N/A"
                    lines.append("  \(d.metric): delta=\(absStr) (\(relStr)) [\(d.interpretation)]")
                }
                try CLIWriter.writeStdoutLine(lines.joined(separator: "\n"))
            }
        }
    }

    private static func formatTelemetryText(_ snap: TelemetrySnapshot) -> String {
        func valStr(_ name: String) -> String {
            guard let m = snap.metrics.first(where: { $0.metric == name }) else { return "unavailable" }
            switch m.value {
            case .double(let d): return String(format: "%.2f", d)
            case .integer(let i):
                if m.unit == .bytes {
                    return String(format: "%.1f MB", UnitConverter.bytesToMegabytes(UInt64(max(0, i))))
                }
                return "\(i)"
            case .string(let s): return s
            case .boolean(let b): return b ? "true" : "false"
            case .none: return m.availability.rawValue
            }
        }
        var summary = String(
            format: "[#%d t=%.3fs] CPU=%@%% MemAct=%@ Comp=%@ Press=%@ Therm=%@",
            snap.sampleIndex,
            snap.samplingDurationMs / 1000.0,
            valStr("cpu.utilization.system"),
            valStr("memory.vm.active"),
            valStr("memory.vm.compressed"),
            valStr("memory.pressure.level"),
            valStr("thermal.state")
        )
        if snap.metrics.contains(where: { $0.metric == "power.cpu.experimental" }) {
            summary += " ExpCPU_W=\(valStr("power.cpu.experimental")) ExpGPU_W=\(valStr("power.gpu.experimental"))"
        }
        return summary
    }
}
