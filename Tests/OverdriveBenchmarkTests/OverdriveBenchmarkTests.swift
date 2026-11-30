import Testing
import Foundation
@testable import OverdriveBenchmark
@testable import OverdriveCore

@Suite("OverdriveBenchmark Tests")
struct OverdriveBenchmarkTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("overdrive_bench_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func validSummaryJSON(n: Int = 100, avg: Double = 50.0, minFPS: Double = 40.0, maxFPS: Double = 60.0, timeS: Double = 2.0, width: Int = 2048, preset: String = "High", includeExtendedControls: Bool = true) -> String {
        let extra = includeExtendedControls ? """
            "macProductName": "MacBook Pro (14-inch, M5)",
            "osVersion": "26.7.2",
            "DRSEnabled": false,
            "fpsClamp": 240,
        """ : ""
        return """
        {
          "RootType": "worldBenchmarkSummary",
          "Data": {
            "gameVersion": "2.31",
            \(extra)
            "renderWidth": \(width),
            "renderHeight": 1280,
            "presetName": "\(preset)",
            "MFXEnabled": true,
            "FSR3FrameGenEnabled": false,
            "averageFps": \(avg),
            "minFps": \(minFPS),
            "maxFps": \(maxFPS),
            "time": \(timeS),
            "frameNumber": \(n)
          }
        }
        """
    }

    @Test("Valid constant and variable CSV statistics match exact mathematical definitions")
    func validCalculations() throws {
        let rows = ["Frame index, Frame time (ms)"] + (0..<100).map { "\($0), 20.00" }
        let (stats, boundS) = try BenchmarkAnalyzer.parseFramesCSV(text: rows.joined(separator: "\n"))
        #expect(abs(boundS - 0.0005) < 1e-9)
        #expect(stats.frameCount == 100)
        #expect(abs(stats.totalDurationSeconds - 2.0) < 1e-9)
        #expect(abs(stats.averageFPS - 50.0) < 1e-9)
        #expect(abs(stats.populationVarianceMs2) < 1e-9)
        #expect(abs(stats.populationStdDevMs) < 1e-9)
        #expect(stats.sufficientFor1PctLow == true)
        #expect(stats.sufficientFor01PctLow == false)

        // Variable dataset: 99 x 10ms + 1 x 100ms
        let varRows = ["Frame index, Frame time (ms)"] + (0..<99).map { "\($0), 10.00" } + ["99, 100.00"]
        let (vStats, _) = try BenchmarkAnalyzer.parseFramesCSV(text: varRows.joined(separator: "\n"))
        #expect(abs(vStats.averageFPS - (100.0 / 1.09)) < 1e-6)
        #expect(abs(vStats.onePctLowFPSSlowest1PctMean - 10.0) < 1e-6)
        #expect(vStats.framesAbove2xMedianCount == 1)
        #expect(vStats.longestConsecutiveSlowFrames == 1)
        #expect(vStats.slowFrameClusterCount == 1)
    }

    @Test("CSV parser supports quoted fields, BOM, CRLF, and rejects malformed structures")
    func strictCSVParsing() throws {
        let bomCRLF = "\u{FEFF}\"Frame index\",\"Frame time (ms)\",\"Note\"\r\n" + (0..<10).map { "\($0),16.00,\"ok, \"\"quoted\"\"\"" }.joined(separator: "\r\n")
        let (stats, _) = try BenchmarkAnalyzer.parseFramesCSV(text: bomCRLF)
        #expect(stats.frameCount == 10)

        let badCSVs = [
            "",
            "Frame index, Frame time (ms)\n",
            "idx,ms\n0,16.0\n",
            "Frame index,Frame index,Frame time (ms)\n0,0,16.0\n",
            "Frame index, Frame index ,Frame time (ms)\n0,0,16.0\n",
            "Frame index, Frame time (ms)\n0,16.0,EXTRA\n",
            "Frame index, Frame time (ms)\n0\n",
            "Frame index, Frame time (ms)\n0,\"16.0\n"
        ]
        for bad in badCSVs {
            #expect(throws: OverdriveError.self) {
                try BenchmarkAnalyzer.parseFramesCSV(text: bad)
            }
        }
    }

    @Test("Frame index continuity rejects gaps, non-zero starts, negatives, duplicates, and overflows")
    func frameIndexContinuity() {
        let cases: [[String]] = [
            ["0, 16.0", "1, 16.0", "3, 16.0"], // gap
            ["1, 16.0", "2, 16.0", "3, 16.0"], // start at 1
            ["-1, 16.0", "0, 16.0"],           // negative
            ["0, 16.0", "0, 16.0"],            // duplicate
            ["0, 16.0", "999999999999999999999999, 16.0"], // overflow
            ["0, 16.0", "1.5, 16.0"]           // fractional
        ]
        for c in cases {
            let text = (["Frame index, Frame time (ms)"] + c).joined(separator: "\n")
            #expect(throws: OverdriveError.self) {
                try BenchmarkAnalyzer.parseFramesCSV(text: text, minFrames: 2)
            }
        }
    }

    @Test("Frame time validation rejects zero, negative, NaN, Infinity, booleans, and non-numeric strings")
    func invalidFrameTimes() {
        for bad in ["0", "-1.5", "nan", "NaN", "inf", "-inf", "Infinity", "", "abc", "true", "1e309"] {
            let rows = ["Frame index, Frame time (ms)"] + (0..<10).map { "\($0), 16.0" } + ["10, \(bad)"]
            #expect(throws: OverdriveError.self) {
                try BenchmarkAnalyzer.parseFramesCSV(text: rows.joined(separator: "\n"))
            }
        }
    }

    @Test("Strict JSON validator rejects duplicate keys, booleans, NaN/Inf, deep nesting, and bad ordering")
    func strictJSONValidation() {
        let badJSONs = [
            "[]",
            "{\"RootType\":\"other\",\"Data\":{}}",
            "{\"RootType\":\"worldBenchmarkSummary\",\"Data\":{\"averageFps\":50}}",
            "{\"RootType\":\"worldBenchmarkSummary\",\"Data\":{\"averageFps\":true,\"minFps\":40,\"maxFps\":60,\"time\":2,\"frameNumber\":100}}",
            "{\"RootType\":\"worldBenchmarkSummary\",\"Data\":{\"averageFps\":50,\"minFps\":40,\"maxFps\":60,\"time\":2,\"frameNumber\":true}}",
            "{\"RootType\":\"worldBenchmarkSummary\",\"Data\":{\"averageFps\":50,\"minFps\":40,\"maxFps\":60,\"time\":2,\"frameNumber\":100.5}}",
            "{\"RootType\":\"worldBenchmarkSummary\",\"Data\":{\"averageFps\":50,\"minFps\":40,\"maxFps\":60,\"time\":0,\"frameNumber\":100}}",
            "{\"RootType\":\"worldBenchmarkSummary\",\"Data\":{\"averageFps\":NaN,\"minFps\":40,\"maxFps\":60,\"time\":2,\"frameNumber\":100}}",
            "{\"RootType\":\"worldBenchmarkSummary\",\"Data\":{\"averageFps\":Infinity,\"minFps\":40,\"maxFps\":60,\"time\":2,\"frameNumber\":100}}",
            "{\"RootType\":\"worldBenchmarkSummary\",\"Data\":{\"averageFps\":50,\"averageFps\":51,\"minFps\":40,\"maxFps\":60,\"time\":2,\"frameNumber\":100}}",
            "{\"RootType\":\"worldBenchmarkSummary\",\"Data\":{\"averageFps\":70,\"minFps\":40,\"maxFps\":60,\"time\":2,\"frameNumber\":100}}"
        ]
        for s in badJSONs {
            #expect(throws: OverdriveError.self) {
                try BenchmarkAnalyzer.parseSummaryJSON(text: s)
            }
        }
        // Excessive nesting (> 32)
        let deep = String(repeating: "[", count: 40) + String(repeating: "]", count: 40)
        #expect(throws: OverdriveError.self) {
            try StrictJSONParser.parse(deep)
        }
    }

    @Test("Completeness verification handles standalone, complete, count mismatch, and duration mismatch")
    func completenessAndDirectory() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let csvURL = dir.appendingPathComponent("frames.csv")
        let sumURL = dir.appendingPathComponent("summary.json")
        let rows = ["Frame index, Frame time (ms)"] + (0..<100).map { "\($0), 20.00" }
        try rows.joined(separator: "\n").write(to: csvURL, atomically: true, encoding: .utf8)

        // Missing summary rejected by default
        #expect(throws: OverdriveError.self) {
            try BenchmarkAnalyzer.analyzeDirectory(dir.path, allowStandalone: false)
        }
        // Allowed explicitly as standalone unverified
        let standalone = try BenchmarkAnalyzer.analyzeDirectory(dir.path, allowStandalone: true)
        #expect(standalone.completenessStatus == .validStandaloneUnverified)

        // Matching summary -> complete_verified
        try validSummaryJSON(n: 100, avg: 50.0, timeS: 2.0).write(to: sumURL, atomically: true, encoding: .utf8)
        let complete = try BenchmarkAnalyzer.analyzeDirectory(dir.path)
        #expect(complete.completenessStatus == .completeVerified)

        // Frame count mismatch
        try validSummaryJSON(n: 101, avg: 50.0, timeS: 2.0).write(to: sumURL, atomically: true, encoding: .utf8)
        #expect(throws: OverdriveError.self) {
            try BenchmarkAnalyzer.analyzeDirectory(dir.path)
        }

        // Duration mismatch exceeding tolerance
        try validSummaryJSON(n: 100, avg: 50.0, timeS: 3.0).write(to: sumURL, atomically: true, encoding: .utf8)
        #expect(throws: OverdriveError.self) {
            try BenchmarkAnalyzer.analyzeDirectory(dir.path)
        }
    }

    @Test("Comparison engine enforces directional interpretation and comparability rules")
    func comparatorRules() throws {
        let dirA = try makeTempDir()
        let dirB = try makeTempDir()
        defer {
            try? FileManager.default.removeItem(at: dirA)
            try? FileManager.default.removeItem(at: dirB)
        }

        let rowsA = ["Frame index, Frame time (ms)"] + (0..<100).map { "\($0), 20.00" }
        let rowsB = ["Frame index, Frame time (ms)"] + (0..<100).map { "\($0), 16.00" }
        try rowsA.joined(separator: "\n").write(to: dirA.appendingPathComponent("frames.csv"), atomically: true, encoding: .utf8)
        try validSummaryJSON(n: 100, avg: 50.0, minFPS: 45.0, maxFPS: 55.0, timeS: 2.0, width: 2048).write(to: dirA.appendingPathComponent("summary.json"), atomically: true, encoding: .utf8)
        try rowsB.joined(separator: "\n").write(to: dirB.appendingPathComponent("frames.csv"), atomically: true, encoding: .utf8)
        try validSummaryJSON(n: 100, avg: 62.5, minFPS: 55.0, maxFPS: 70.0, timeS: 1.6, width: 1600).write(to: dirB.appendingPathComponent("summary.json"), atomically: true, encoding: .utf8)

        let repA = try BenchmarkAnalyzer.analyzeDirectory(dirA.path)
        let repB = try BenchmarkAnalyzer.analyzeDirectory(dirB.path)

        let cmpIncompatible = try BenchmarkComparator.compare(baseline: repA, candidate: repB, category: .equivalentVisualQuality)
        #expect(cmpIncompatible.comparability == .incompatible)

        let cmpTradeoff = try BenchmarkComparator.compare(baseline: repA, candidate: repB, category: .qualityPerformanceTradeoff)
        #expect(cmpTradeoff.comparability == .partiallyComparable)
        let fpsDelta = cmpTradeoff.deltas.first { $0.metric == "avg_fps" }
        #expect(fpsDelta?.interpretation == "higher_favorable")
        let ftDelta = cmpTradeoff.deltas.first { $0.metric == "median_frame_time_ms" }
        #expect(ftDelta?.interpretation == "lower_favorable")
    }

    @Test("Deterministic fuzz-style malformed input verification never crashes")
    func deterministicMalformedFuzz() {
        var seed: UInt64 = 0x5EED_C0DE
        func nextByte() -> UInt8 {
            seed = seed &* 6364136223846793005 &+ 1
            return UInt8((seed >> 32) & 0xFF)
        }
        let alphabet = Array("0123456789.,\"\r\n{}[]:truefalsenullNaNInf-\t ".utf8)
        for _ in 0..<50 {
            let len = Int(nextByte() % 120) + 1
            let bytes = (0..<len).map { _ in alphabet[Int(nextByte()) % alphabet.count] }
            let s = String(decoding: bytes, as: UTF8.self)
            _ = try? StrictCSVParser.parse(s)
            _ = try? StrictJSONParser.parse(s)
        }
    }

    @Test("Per-token decimal rounding bound rejects coarse precision mismatch and scientific notation")
    func perTokenRoundingAndScientificNotation() throws {
        // 19 frames at 1 decimal (0.05 ms bound each -> 0.95 ms) + 1 frame at 4 decimals (0.00005 ms)
        // Total per-token rounding bound = 0.95005 ms = 0.00095005 s (NOT maxDecimals=4 -> 0.000001 s!)
        let rows = ["Frame index, Frame time (ms)"] + (0..<19).map { "\($0), 20.0" } + ["19, 20.0000"]
        let (stats, boundS) = try BenchmarkAnalyzer.parseFramesCSV(text: rows.joined(separator: "\n"))
        #expect(stats.frameCount == 20)
        #expect(abs(boundS - 0.00095005) < 1e-9)

        // Scientific notation explicitly rejected by fixed-decimal schema
        let sciRows = ["Frame index, Frame time (ms)"] + (0..<10).map { "\($0), 16.0" } + ["10, 1.6e1"]
        #expect(throws: OverdriveError.self) {
            try BenchmarkAnalyzer.parseFramesCSV(text: sciRows.joined(separator: "\n"))
        }
    }

    @Test("FileStabilityChecker rejects symlinks via O_NOFOLLOW")
    func fileStabilityRejectsSymlinks() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let target = dir.appendingPathComponent("real.csv")
        let link = dir.appendingPathComponent("link.csv")
        let rows = ["Frame index, Frame time (ms)"] + (0..<10).map { "\($0), 16.0" }
        try rows.joined(separator: "\n").write(to: target, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        #expect(throws: OverdriveError.self) {
            try FileStabilityChecker.readStableUTF8(atPath: link.path, maxBytes: 1024 * 1024)
        }
    }

    @Test("Comparator never classifies runs with missing essential metadata as comparable")
    func comparatorRejectsEqualNilAsComparable() throws {
        let dirA = try makeTempDir()
        let dirB = try makeTempDir()
        defer {
            try? FileManager.default.removeItem(at: dirA)
            try? FileManager.default.removeItem(at: dirB)
        }
        let rows = ["Frame index, Frame time (ms)"] + (0..<100).map { "\($0), 20.00" }
        // Summary missing drsEnabled, fpsClamp, macProductName, osVersion (both nil)
        let minimalSummary = validSummaryJSON(n: 100, avg: 50.0, minFPS: 45.0, maxFPS: 55.0, timeS: 2.0, width: 2048, includeExtendedControls: false)
        try rows.joined(separator: "\n").write(to: dirA.appendingPathComponent("frames.csv"), atomically: true, encoding: .utf8)
        try minimalSummary.write(to: dirA.appendingPathComponent("summary.json"), atomically: true, encoding: .utf8)
        try rows.joined(separator: "\n").write(to: dirB.appendingPathComponent("frames.csv"), atomically: true, encoding: .utf8)
        try minimalSummary.write(to: dirB.appendingPathComponent("summary.json"), atomically: true, encoding: .utf8)

        let repA = try BenchmarkAnalyzer.analyzeDirectory(dirA.path)
        let repB = try BenchmarkAnalyzer.analyzeDirectory(dirB.path)
        let cmp = try BenchmarkComparator.compare(baseline: repA, candidate: repB, category: .equivalentVisualQuality)
        #expect(cmp.comparability == .descriptiveOnly)
        #expect(cmp.warnings.contains(where: { $0.contains("missing_essential_metadata") }))
    }

    @Test(
        "Real Cyberpunk 2077 historical benchmark reproduces Milestone 0 verified figures",
        .enabled(if: FileManager.default.fileExists(
            atPath: BenchmarkDiscovery.defaultCyberpunkResultsURL().appendingPathComponent("benchmark_2026-11-15_15-09-42").path
        ))
    )
    func realCyberpunkBenchmarkReproduction() throws {
        let dir = BenchmarkDiscovery.defaultCyberpunkResultsURL().appendingPathComponent("benchmark_2026-11-15_15-09-42")
        let report = try BenchmarkAnalyzer.analyzeDirectory(dir.path)
        #expect(report.completenessStatus == .completeVerified)
        #expect(report.frameStats.frameCount == 3163)
        #expect(report.frameStats.recordedFrameCount == 3163)
        #expect(report.frameStats.renderedFrameCount == 3163)
        #expect(report.frameStats.generatedFrameCount == 0)
        #expect(report.frameStats.presentationFrameCount == 3163)
        #expect(report.frameStats.frameGenerationStatus == .disabled)
        #expect(abs(report.frameStats.totalDurationSeconds - 64.241450) < 1e-6)
        #expect(abs(report.frameStats.averageFPS - 49.236124) < 1e-5)
        #expect(abs(report.frameStats.medianFrameTimeMs - 20.76) < 1e-6)
        #expect(abs(report.frameStats.p95FrameTimeMs - 29.12) < 1e-6)
        #expect(abs(report.frameStats.p99FrameTimeMs - 29.24) < 1e-6)
        #expect(abs(report.frameStats.p999FrameTimeMs - 29.34) < 1e-6)
        #expect(abs(report.frameStats.onePctLowFPSSlowest1PctMean - 33.714731) < 1e-4)
        #expect(abs((report.summaryMetadata?.gameReportedAverageFPS ?? 0) - 49.242565) < 1e-5)
    }

    @Test("Configuration snapshot hashes canonical groups, preserves unknown options, and detects mid-run or cross-run diffs")
    func configurationSnapshotAndComparatorChecks() throws {
        func makeConfigJSON(resolution: String, giRange: String, unknownOption: String = "Alpha", volume: Int = 80) -> String {
            """
            {
              "version": 140,
              "data": [
                {
                  "group_name": "/audio/volume",
                  "options": [
                    {"name": "MasterVolume", "type": "int", "value": \(volume)}
                  ]
                },
                {
                  "group_name": "/video/display",
                  "options": [
                    {"name": "Resolution", "type": "string_list", "value": "\(resolution)", "index": 3},
                    {"name": "VSync", "type": "string_list", "value": "UI-Settings-Video-QualitySetting-Off", "index": 0},
                    {"name": "MaximumFPS_OnOff", "type": "bool", "value": true},
                    {"name": "MaximumFPS_Value", "type": "int", "value": 240}
                  ]
                },
                {
                  "group_name": "/graphics/presets",
                  "options": [
                    {"name": "ResolutionScaling", "type": "string_list", "value": "FSR2", "index": 1},
                    {"name": "FSR3_FrameGeneration", "type": "bool", "value": true},
                    {"name": "DynamicResolutionScaling", "type": "bool", "value": false}
                  ]
                },
                {
                  "group_name": "/graphics/advanced",
                  "options": [
                    {"name": "GlobaIlluminationRange", "type": "string_list", "value": "\(giRange)", "index": 0},
                    {"name": "CustomExperimentalFlag", "type": "string", "value": "\(unknownOption)"}
                  ]
                },
                {
                  "group_name": "/gameplay/performance",
                  "options": [
                    {"name": "CrowdDensity", "type": "name_list", "value": "Medium", "index": 1}
                  ]
                }
              ]
            }
            """
        }

        let snapA = try CyberpunkConfigSnapshot.parse(text: makeConfigJSON(resolution: "1800x1125", giRange: "High", unknownOption: "Alpha", volume: 80))
        let snapAudioChanged = try CyberpunkConfigSnapshot.parse(text: makeConfigJSON(resolution: "1800x1125", giRange: "High", unknownOption: "Alpha", volume: 40))
        let snapUnknownChanged = try CyberpunkConfigSnapshot.parse(text: makeConfigJSON(resolution: "1800x1125", giRange: "High", unknownOption: "Beta", volume: 80))
        let snapGIChanged = try CyberpunkConfigSnapshot.parse(text: makeConfigJSON(resolution: "1800x1125", giRange: "Medium", unknownOption: "Alpha", volume: 80))

        #expect(snapA.settingsVersion == 140)
        #expect(snapA.summary.resolution == "1800x1125")
        #expect(snapA.summary.globalIlluminationRange == "High")
        #expect(snapA.summary.crowdDensity == "Medium")
        #expect(snapA.canonicalSettingsSHA256 == snapAudioChanged.canonicalSettingsSHA256)
        #expect(snapA.fullCanonicalSHA256 != snapAudioChanged.fullCanonicalSHA256)
        #expect(snapA.canonicalSettingsSHA256 != snapUnknownChanged.canonicalSettingsSHA256)
        #expect(snapA.canonicalSettingsSHA256 != snapGIChanged.canonicalSettingsSHA256)

        let diffs = CyberpunkConfigSnapshot.diff(from: snapA, to: snapUnknownChanged)
        #expect(diffs.count == 1)
        #expect(diffs[0].optionName == "CustomExperimentalFlag")

        // Verify comparator rejects mid-run mutation and cross-run setting drift
        let dirA = try makeTempDir()
        let dirB = try makeTempDir()
        defer {
            try? FileManager.default.removeItem(at: dirA)
            try? FileManager.default.removeItem(at: dirB)
        }
        let rows = ["Frame index, Frame time (ms)"] + (0..<100).map { "\($0), 20.00" }
        let summary = validSummaryJSON(n: 100, avg: 50.0, minFPS: 45.0, maxFPS: 55.0, timeS: 2.0, width: 1800)
        try rows.joined(separator: "\n").write(to: dirA.appendingPathComponent("frames.csv"), atomically: true, encoding: .utf8)
        try summary.write(to: dirA.appendingPathComponent("summary.json"), atomically: true, encoding: .utf8)
        try rows.joined(separator: "\n").write(to: dirB.appendingPathComponent("frames.csv"), atomically: true, encoding: .utf8)
        try summary.write(to: dirB.appendingPathComponent("summary.json"), atomically: true, encoding: .utf8)
        let repA = try BenchmarkAnalyzer.analyzeDirectory(dirA.path)
        let repB = try BenchmarkAnalyzer.analyzeDirectory(dirB.path)

        let matched = try BenchmarkComparator.compare(
            baseline: repA, candidate: repB, category: .equivalentVisualQuality,
            baselinePreConfig: snapA, baselinePostConfig: snapA,
            candidatePreConfig: snapAudioChanged, candidatePostConfig: snapAudioChanged
        )
        #expect(matched.comparability == .comparable)

        let mutated = try BenchmarkComparator.compare(
            baseline: repA, candidate: repB, category: .equivalentVisualQuality,
            baselinePreConfig: snapA, baselinePostConfig: snapUnknownChanged,
            candidatePreConfig: snapA, candidatePostConfig: snapA
        )
        #expect(mutated.comparability == .incompatible)
        #expect(mutated.warnings.contains(where: { $0.contains("baseline_config_mutated_mid_run") }))

        let mismatched = try BenchmarkComparator.compare(
            baseline: repA, candidate: repB, category: .equivalentVisualQuality,
            baselinePreConfig: snapA, baselinePostConfig: snapA,
            candidatePreConfig: snapGIChanged, candidatePostConfig: snapGIChanged
        )
        #expect(mismatched.comparability == .incompatible)
        #expect(mismatched.warnings.contains(where: { $0.contains("config_snapshot_differs") }))
    }

    @Test(
        "Read-only snapshot captures host Cyberpunk UserSettings.json cleanly",
        .enabled(if: FileManager.default.fileExists(atPath: CyberpunkConfigSnapshot.defaultCyberpunkUserSettingsURL().path))
    )
    func realCyberpunkConfigSnapshotReadOnly() throws {
        let snap = try CyberpunkConfigSnapshot.capture()
        #expect(snap.settingsVersion == 140)
        #expect(snap.rawFileSHA256.count == 64)
        #expect(snap.canonicalSettingsSHA256.count == 64)
        #expect(snap.summary.resolution != nil)
    }

    @Test("Frame-generation accounting validates enabled 2:1, disabled 1:1, missing metadata, unexpected ratios, and corrupted columns")
    func frameGenerationAccountingValidation() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let csvURL = dir.appendingPathComponent("frames.csv")
        let sumURL = dir.appendingPathComponent("summary.json")

        let fgEnabledCSV = (["Frame index, Frame time (ms), FSR3 Frame Generation (ms), CPU memory (MB), GPU memory (MB)"]
            + (0..<100).map { "\($0), 20.00, 10.00, 2000.00, 3000.00" }).joined(separator: "\n")
        let fgDisabledCSV = (["Frame index, Frame time (ms), FSR3 Frame Generation (ms), CPU memory (MB), GPU memory (MB)"]
            + (0..<100).map { "\($0), 20.00, 20.00, 2000.00, 3000.00" }).joined(separator: "\n")

        func summaryJSON(frameNumber: Int, avgFps: Double, timeS: Double = 2.0, fsr3FG: Bool?, fgType: Int? = nil) -> String {
            let fgLine = fsr3FG.map { "\"FSR3FrameGenEnabled\": \($0)," } ?? ""
            let typeLine = fgType.map { "\"frameGenerationType\": \($0)," } ?? ""
            return """
            {
              "RootType": "worldBenchmarkSummary",
              "Data": {
                "gameVersion": "2.31",
                "renderWidth": 1800,
                "renderHeight": 1125,
                "presetName": "Custom",
                "MFXEnabled": true,
                \(fgLine)
                \(typeLine)
                "averageFps": \(avgFps),
                "minFps": \(avgFps - 5.0),
                "maxFps": \(avgFps + 5.0),
                "time": \(timeS),
                "frameNumber": \(frameNumber)
              }
            }
            """
        }

        // 1. Valid FG enabled (2:1 exact with matching CSV column & presented summary FPS)
        try fgEnabledCSV.write(to: csvURL, atomically: true, encoding: .utf8)
        try summaryJSON(frameNumber: 200, avgFps: 100.0, fsr3FG: true, fgType: 1).write(to: sumURL, atomically: true, encoding: .utf8)
        let fgReport = try BenchmarkAnalyzer.analyzeDirectory(dir.path)
        #expect(fgReport.completenessStatus == .completeVerified)
        #expect(fgReport.frameStats.recordedFrameCount == 100)
        #expect(fgReport.frameStats.renderedFrameCount == 100)
        #expect(fgReport.frameStats.generatedFrameCount == 100)
        #expect(fgReport.frameStats.presentationFrameCount == 200)
        #expect(abs(fgReport.frameStats.renderedAverageFPS - 50.0) < 1e-6)
        #expect(abs((fgReport.frameStats.presentationAverageFPS ?? 0) - 100.0) < 1e-6)
        #expect(fgReport.frameStats.frameGenerationStatus == .fsr3Enabled2x)

        // 2. Valid FG disabled (1:1)
        try fgDisabledCSV.write(to: csvURL, atomically: true, encoding: .utf8)
        try summaryJSON(frameNumber: 100, avgFps: 50.0, fsr3FG: false, fgType: 0).write(to: sumURL, atomically: true, encoding: .utf8)
        let noFgReport = try BenchmarkAnalyzer.analyzeDirectory(dir.path)
        #expect(noFgReport.completenessStatus == .completeVerified)
        #expect(noFgReport.frameStats.generatedFrameCount == 0)
        #expect(noFgReport.frameStats.presentationFrameCount == 100)
        #expect(noFgReport.frameStats.frameGenerationStatus == .disabled)

        // 3. Reject 2:1 count when FG is disabled
        try summaryJSON(frameNumber: 200, avgFps: 100.0, fsr3FG: false, fgType: 0).write(to: sumURL, atomically: true, encoding: .utf8)
        #expect(throws: OverdriveError.self) { _ = try BenchmarkAnalyzer.analyzeDirectory(dir.path) }

        // 4. Reject 2:1 count when FG metadata is missing (never multiply blindly!)
        try fgEnabledCSV.write(to: csvURL, atomically: true, encoding: .utf8)
        try summaryJSON(frameNumber: 200, avgFps: 100.0, fsr3FG: nil, fgType: nil).write(to: sumURL, atomically: true, encoding: .utf8)
        #expect(throws: OverdriveError.self) { _ = try BenchmarkAnalyzer.analyzeDirectory(dir.path) }

        // 5. Allow 1:1 when FG metadata is missing and CSV shows 1:1
        try fgDisabledCSV.write(to: csvURL, atomically: true, encoding: .utf8)
        try summaryJSON(frameNumber: 100, avgFps: 50.0, fsr3FG: nil, fgType: nil).write(to: sumURL, atomically: true, encoding: .utf8)
        let missingMetaOK = try BenchmarkAnalyzer.analyzeDirectory(dir.path)
        #expect(missingMetaOK.frameStats.frameGenerationStatus == .unknownMetadataMissing)

        // 6. Reject unexpected 3:1 or off-by-one ratio even with FSR3FrameGenEnabled=true
        try fgEnabledCSV.write(to: csvURL, atomically: true, encoding: .utf8)
        try summaryJSON(frameNumber: 300, avgFps: 150.0, fsr3FG: true, fgType: 1).write(to: sumURL, atomically: true, encoding: .utf8)
        #expect(throws: OverdriveError.self) { _ = try BenchmarkAnalyzer.analyzeDirectory(dir.path) }

        // 7. Reject mismatched CSV FG column (1:1 column when summary claims FSR3FrameGenEnabled=true and 2:1 counts)
        try fgDisabledCSV.write(to: csvURL, atomically: true, encoding: .utf8)
        try summaryJSON(frameNumber: 200, avgFps: 100.0, fsr3FG: true, fgType: 1).write(to: sumURL, atomically: true, encoding: .utf8)
        #expect(throws: OverdriveError.self) { _ = try BenchmarkAnalyzer.analyzeDirectory(dir.path) }

        // 8. Reject corrupted token inside FSR3 Frame Generation (ms) column
        let badFgColCSV = (["Frame index, Frame time (ms), FSR3 Frame Generation (ms), CPU memory (MB), GPU memory (MB)"]
            + (0..<99).map { "\($0), 20.00, 10.00, 2000.00, 3000.00" }
            + ["99, 20.00, NaN, 2000.00, 3000.00"]).joined(separator: "\n")
        try badFgColCSV.write(to: csvURL, atomically: true, encoding: .utf8)
        try summaryJSON(frameNumber: 200, avgFps: 100.0, fsr3FG: true, fgType: 1).write(to: sumURL, atomically: true, encoding: .utf8)
        #expect(throws: OverdriveError.self) { _ = try BenchmarkAnalyzer.analyzeDirectory(dir.path) }

        // 9. Reject FSR3FrameGenEnabled=true without explicit frameGenerationType == 1
        try fgEnabledCSV.write(to: csvURL, atomically: true, encoding: .utf8)
        try summaryJSON(frameNumber: 200, avgFps: 100.0, fsr3FG: true, fgType: nil).write(to: sumURL, atomically: true, encoding: .utf8)
        #expect(throws: OverdriveError.self) { _ = try BenchmarkAnalyzer.analyzeDirectory(dir.path) }

        // 10. Reject FSR3FrameGenEnabled=true + frameGenerationType=1 when CSV lacks 'FSR3 Frame Generation (ms)' column
        let twoColCSV = (["Frame index, Frame time (ms)"] + (0..<100).map { "\($0), 20.00" }).joined(separator: "\n")
        try twoColCSV.write(to: csvURL, atomically: true, encoding: .utf8)
        try summaryJSON(frameNumber: 200, avgFps: 100.0, fsr3FG: true, fgType: 1).write(to: sumURL, atomically: true, encoding: .utf8)
        #expect(throws: OverdriveError.self) { _ = try BenchmarkAnalyzer.analyzeDirectory(dir.path) }
    }

    @Test(
        "Real E3-01 r2 Cyberpunk FSR3 Frame Generation artifact (3060 rendered / 6120 presented) verifies strictly",
        .enabled(if: FileManager.default.fileExists(
            atPath: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("phase-3/experiments/E3-01/trials/E3-01_active_3d_r2/raw/benchmark_artifact/summary.json").path
        ))
    )
    func realR2FSR3FrameGenerationBenchmarkVerification() throws {
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("phase-3/experiments/E3-01/trials/E3-01_active_3d_r2/raw/benchmark_artifact").path
        let report = try BenchmarkAnalyzer.analyzeDirectory(dir)
        #expect(report.completenessStatus == .completeVerified)
        #expect(report.frameStats.recordedFrameCount == 3060)
        #expect(report.frameStats.renderedFrameCount == 3060)
        #expect(report.frameStats.generatedFrameCount == 3060)
        #expect(report.frameStats.presentationFrameCount == 6120)
        #expect(report.frameStats.frameGenerationStatus == .fsr3Enabled2x)
        #expect(abs(report.frameStats.totalDurationSeconds - 64.246120) < 1e-6)
        #expect(abs(report.frameStats.renderedAverageFPS - 47.629335) < 1e-4)
        #expect(abs((report.frameStats.presentationAverageFPS ?? 0) - 95.258671) < 1e-4)
        #expect(abs((report.summaryMetadata?.gameReportedAverageFPS ?? 0) - 95.259743) < 1e-4)
    }
}
