import Foundation
import OverdriveCore

public enum BenchmarkCompletenessStatus: String, Codable, Sendable, Equatable {
    case completeVerified = "complete_verified"
    case validStandaloneUnverified = "valid_standalone_unverified"
    case incomplete = "incomplete"
    case inconsistent = "inconsistent"
    case unsupportedSchema = "unsupported_schema"
    case invalid = "invalid"
}

public enum FrameGenerationStatus: String, Codable, Sendable, Equatable {
    case disabled = "disabled"
    case fsr3Enabled2x = "fsr3_enabled_2x"
    case standaloneInferredDisabled = "standalone_inferred_disabled_unverified"
    case standaloneInferred2xUnverified = "standalone_inferred_2x_unverified"
    case unknownMetadataMissing = "unknown_metadata_missing"
}

public struct CyberpunkSummaryMetadata: Codable, Sendable, Equatable {
    public let gameVersion: String?
    public let macProductName: String?
    public let osVersion: String?
    public let renderWidth: Int64?
    public let renderHeight: Int64?
    public let presetName: String?
    public let mfxEnabled: Bool?
    public let fsr3FrameGenEnabled: Bool?
    public let frameGenerationType: Int64?
    public let dlssFrameGenEnabled: Bool?
    public let dlssMultiFrameGenEnabled: Bool?
    public let xessFrameGenEnabled: Bool?
    public let drsEnabled: Bool?
    public let fpsClamp: Int64?
    public let gameReportedAverageFPS: Double
    public let gameReportedMinFPS: Double
    public let gameReportedMaxFPS: Double
    public let gameReportedTimeSeconds: Double
    public let gameReportedFrameNumber: Int64

    enum CodingKeys: String, CodingKey {
        case gameVersion = "game_version"
        case macProductName = "mac_product_name"
        case osVersion = "os_version"
        case renderWidth = "render_width"
        case renderHeight = "render_height"
        case presetName = "preset_name"
        case mfxEnabled = "mfx_enabled"
        case fsr3FrameGenEnabled = "fsr3_frame_gen_enabled"
        case frameGenerationType = "frame_generation_type"
        case dlssFrameGenEnabled = "dlss_frame_gen_enabled"
        case dlssMultiFrameGenEnabled = "dlss_multi_frame_gen_enabled"
        case xessFrameGenEnabled = "xess_frame_gen_enabled"
        case drsEnabled = "drs_enabled"
        case fpsClamp = "fps_clamp"
        case gameReportedAverageFPS = "game_reported_average_fps"
        case gameReportedMinFPS = "game_reported_min_fps"
        case gameReportedMaxFPS = "game_reported_max_fps"
        case gameReportedTimeSeconds = "game_reported_time_s"
        case gameReportedFrameNumber = "game_reported_frame_number"
    }
}

public struct BenchmarkFrameStatistics: Codable, Sendable, Equatable {
    public let frameCount: Int
    public let recordedFrameCount: Int
    public let renderedFrameCount: Int
    public let generatedFrameCount: Int?
    public let presentationFrameCount: Int?
    public let totalDurationSeconds: Double
    public let averageFPS: Double
    public let renderedAverageFPS: Double
    public let presentationAverageFPS: Double?
    public let frameGenerationStatus: FrameGenerationStatus
    public let frameTimeMetricSemantics: String
    public let fgColumnDetected: Bool
    public let fgColumnHalfFrameTimeMatchRatio: Double?
    public let fgColumnEqualFrameTimeMatchRatio: Double?
    public let minFrameTimeMs: Double
    public let maxFrameTimeMs: Double
    public let minInstantaneousReciprocalFPS: Double
    public let maxInstantaneousReciprocalFPS: Double
    public let meanFrameTimeMs: Double
    public let medianFrameTimeMs: Double
    public let p95FrameTimeMs: Double
    public let p99FrameTimeMs: Double
    public let p999FrameTimeMs: Double
    public let populationVarianceMs2: Double
    public let populationStdDevMs: Double
    public let onePctLowFPSReciprocalP99: Double
    public let onePctLowFPSSlowest1PctMean: Double
    public let pointOnePctLowFPSReciprocalP999: Double
    public let pointOnePctLowFPSSlowest01PctMean: Double
    public let sufficientFor1PctLow: Bool
    public let sufficientFor01PctLow: Bool
    public let relativeSlowThreshold2xMedianMs: Double
    public let framesAbove2xMedianCount: Int
    public let framesAbove2xMedianPercent: Double
    public let longestConsecutiveSlowFrames: Int
    public let slowFrameClusterCount: Int

    enum CodingKeys: String, CodingKey {
        case frameCount = "frame_count"
        case recordedFrameCount = "recorded_frame_count"
        case renderedFrameCount = "rendered_frame_count"
        case generatedFrameCount = "generated_frame_count"
        case presentationFrameCount = "presentation_frame_count"
        case totalDurationSeconds = "total_duration_s"
        case averageFPS = "avg_fps"
        case renderedAverageFPS = "rendered_avg_fps"
        case presentationAverageFPS = "presentation_avg_fps"
        case frameGenerationStatus = "frame_generation_status"
        case frameTimeMetricSemantics = "frame_time_metric_semantics"
        case fgColumnDetected = "fg_column_detected"
        case fgColumnHalfFrameTimeMatchRatio = "fg_column_half_frame_time_match_ratio"
        case fgColumnEqualFrameTimeMatchRatio = "fg_column_equal_frame_time_match_ratio"
        case minFrameTimeMs = "min_frame_time_ms"
        case maxFrameTimeMs = "max_frame_time_ms"
        case minInstantaneousReciprocalFPS = "min_instantaneous_reciprocal_fps"
        case maxInstantaneousReciprocalFPS = "max_instantaneous_reciprocal_fps"
        case meanFrameTimeMs = "mean_frame_time_ms"
        case medianFrameTimeMs = "median_frame_time_ms"
        case p95FrameTimeMs = "p95_frame_time_ms"
        case p99FrameTimeMs = "p99_frame_time_ms"
        case p999FrameTimeMs = "p999_frame_time_ms"
        case populationVarianceMs2 = "population_variance_ms2"
        case populationStdDevMs = "population_stddev_ms"
        case onePctLowFPSReciprocalP99 = "one_pct_low_fps_reciprocal_p99"
        case onePctLowFPSSlowest1PctMean = "one_pct_low_fps_slowest_1pct_mean"
        case pointOnePctLowFPSReciprocalP999 = "point_one_pct_low_fps_reciprocal_p999"
        case pointOnePctLowFPSSlowest01PctMean = "point_one_pct_low_fps_slowest_01pct_mean"
        case sufficientFor1PctLow = "sufficient_for_1pct_low"
        case sufficientFor01PctLow = "sufficient_for_01pct_low"
        case relativeSlowThreshold2xMedianMs = "relative_slow_threshold_2x_median_ms"
        case framesAbove2xMedianCount = "frames_above_2x_median_count"
        case framesAbove2xMedianPercent = "frames_above_2x_median_percent"
        case longestConsecutiveSlowFrames = "longest_consecutive_slow_frames"
        case slowFrameClusterCount = "slow_frame_cluster_count"
    }

    public func withVerifiedFrameGeneration(
        status: FrameGenerationStatus,
        generatedFrameCount: Int?,
        presentationFrameCount: Int?,
        presentationAverageFPS: Double?,
        semantics: String
    ) -> BenchmarkFrameStatistics {
        BenchmarkFrameStatistics(
            frameCount: frameCount,
            recordedFrameCount: recordedFrameCount,
            renderedFrameCount: renderedFrameCount,
            generatedFrameCount: generatedFrameCount,
            presentationFrameCount: presentationFrameCount,
            totalDurationSeconds: totalDurationSeconds,
            averageFPS: averageFPS,
            renderedAverageFPS: renderedAverageFPS,
            presentationAverageFPS: presentationAverageFPS,
            frameGenerationStatus: status,
            frameTimeMetricSemantics: semantics,
            fgColumnDetected: fgColumnDetected,
            fgColumnHalfFrameTimeMatchRatio: fgColumnHalfFrameTimeMatchRatio,
            fgColumnEqualFrameTimeMatchRatio: fgColumnEqualFrameTimeMatchRatio,
            minFrameTimeMs: minFrameTimeMs,
            maxFrameTimeMs: maxFrameTimeMs,
            minInstantaneousReciprocalFPS: minInstantaneousReciprocalFPS,
            maxInstantaneousReciprocalFPS: maxInstantaneousReciprocalFPS,
            meanFrameTimeMs: meanFrameTimeMs,
            medianFrameTimeMs: medianFrameTimeMs,
            p95FrameTimeMs: p95FrameTimeMs,
            p99FrameTimeMs: p99FrameTimeMs,
            p999FrameTimeMs: p999FrameTimeMs,
            populationVarianceMs2: populationVarianceMs2,
            populationStdDevMs: populationStdDevMs,
            onePctLowFPSReciprocalP99: onePctLowFPSReciprocalP99,
            onePctLowFPSSlowest1PctMean: onePctLowFPSSlowest1PctMean,
            pointOnePctLowFPSReciprocalP999: pointOnePctLowFPSReciprocalP999,
            pointOnePctLowFPSSlowest01PctMean: pointOnePctLowFPSSlowest01PctMean,
            sufficientFor1PctLow: sufficientFor1PctLow,
            sufficientFor01PctLow: sufficientFor01PctLow,
            relativeSlowThreshold2xMedianMs: relativeSlowThreshold2xMedianMs,
            framesAbove2xMedianCount: framesAbove2xMedianCount,
            framesAbove2xMedianPercent: framesAbove2xMedianPercent,
            longestConsecutiveSlowFrames: longestConsecutiveSlowFrames,
            slowFrameClusterCount: slowFrameClusterCount
        )
    }
}

public struct BenchmarkAnalysisReport: Codable, Sendable, Equatable {
    public let schemaVersion: String
    public let gameId: String
    public let completenessStatus: BenchmarkCompletenessStatus
    public let durationToleranceSeconds: Double?
    public let durationDiffSeconds: Double?
    public let fpsTolerance: Double?
    public let fpsDiff: Double?
    public let frameStats: BenchmarkFrameStatistics
    public let summaryMetadata: CyberpunkSummaryMetadata?
    public let methodologyNotes: [String]

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case gameId = "game_id"
        case completenessStatus = "completeness_status"
        case durationToleranceSeconds = "duration_tolerance_s"
        case durationDiffSeconds = "duration_diff_s"
        case fpsTolerance = "fps_tolerance"
        case fpsDiff = "fps_diff"
        case frameStats = "frame_stats"
        case summaryMetadata = "summary_metadata"
        case methodologyNotes = "methodology_notes"
    }
}

public enum BenchmarkAnalyzer {
    public static let maxCSVBytes: Int64 = 64 * 1024 * 1024
    public static let maxJSONBytes: Int64 = 4 * 1024 * 1024
    /// Small margin (0.1 ms) covering IEEE-754 float accumulation & summary serialization precision.
    public static let floatAccumulationMarginSeconds: Double = 0.0001

    /// Neumaier compensated summation for numerical stability across large frame counts.
    public static func compensatedSum(_ values: [Double]) -> Double {
        var sum = 0.0
        var c = 0.0
        for v in values {
            let t = sum + v
            if abs(sum) >= abs(v) {
                c += (sum - t) + v
            } else {
                c += (v - t) + sum
            }
            sum = t
        }
        return sum + c
    }

    public static func percentileSorted(_ sorted: [Double], percentile: Double) throws -> Double {
        guard !sorted.isEmpty else {
            throw OverdriveError.insufficientSamples("Empty dataset for percentile")
        }
        if sorted.count == 1 { return sorted[0] }
        let rank = (percentile / 100.0) * Double(sorted.count - 1)
        let lo = Int(floor(rank))
        let hi = Int(ceil(rank))
        let frac = rank - Double(lo)
        return sorted[lo] * (1.0 - frac) + sorted[hi] * frac
    }

    /// Parses a fixed-decimal CSV frame-time token (scientific notation explicitly rejected by schema)
    /// and returns its value in milliseconds along with its individual half-ULP decimal rounding bound (ms).
    public static func parseFixedDecimalFrameTimeToken(_ token: String, rowLineNo: Int) throws -> (ms: Double, halfUnitBoundMs: Double) {
        if token.contains("e") || token.contains("E") {
            throw OverdriveError.unsupportedSchema("Scientific notation '\(token)' is not supported in fixed-decimal frames.csv schema at row \(rowLineNo)")
        }
        let lower = token.lowercased()
        guard lower != "true" && lower != "false" else {
            throw OverdriveError.malformedBenchmark("Boolean not permitted in numeric CSV column at row \(rowLineNo)")
        }
        guard let ft = Double(token), ft.isFinite && ft > 0.0 else {
            throw OverdriveError.malformedBenchmark("Invalid or non-positive frame time '\(token)' at row \(rowLineNo)")
        }
        let decimals: Int
        if let dot = token.firstIndex(of: ".") {
            decimals = min(9, token.distance(from: token.index(after: dot), to: token.endIndex))
        } else {
            decimals = 0
        }
        let halfUnitMs = 0.5 * pow(10.0, Double(-decimals))
        return (ft, halfUnitMs)
    }

    public static func parseFramesCSV(text: String, minFrames: Int = 10) throws -> (stats: BenchmarkFrameStatistics, cumulativeRoundingBoundSeconds: Double) {
        let table = try StrictCSVParser.parse(text)
        let idxCol: Int
        let ftCol: Int
        guard let iIdx = table.normalizedHeaders.firstIndex(of: "Frame index"),
              let iFt = table.normalizedHeaders.firstIndex(of: "Frame time (ms)") else {
            throw OverdriveError.unsupportedSchema("CSV missing required columns 'Frame index' and 'Frame time (ms)'")
        }
        idxCol = iIdx
        ftCol = iFt
        let fgCol = table.normalizedHeaders.firstIndex(of: "FSR3 Frame Generation (ms)")

        var frameTimes: [Double] = []
        var perFrameHalfBoundsMs: [Double] = []
        var fgEqualMatchCount = 0
        var fgHalfMatchCount = 0
        frameTimes.reserveCapacity(table.rows.count)
        perFrameHalfBoundsMs.reserveCapacity(table.rows.count)
        var expectedIndex: Int64 = 0

        for (rowIdx, row) in table.rows.enumerated() {
            let lineNo = rowIdx + 2
            let rawIdx = row[idxCol].trimmingCharacters(in: .whitespacesAndNewlines)
            let rawFT = row[ftCol].trimmingCharacters(in: .whitespacesAndNewlines)

            guard !rawIdx.isEmpty && !rawFT.isEmpty else {
                throw OverdriveError.malformedBenchmark("Empty required value at CSV row \(lineNo)")
            }
            let lowerIdx = rawIdx.lowercased()
            guard lowerIdx != "true" && lowerIdx != "false" else {
                throw OverdriveError.malformedBenchmark("Boolean not permitted in numeric CSV column at row \(lineNo)")
            }
            guard let frameIdx = Int64(rawIdx) else {
                throw OverdriveError.malformedBenchmark("Invalid integer frame index '\(rawIdx)' at row \(lineNo)")
            }
            guard frameIdx >= 0 && frameIdx <= 10_000_000 else {
                throw OverdriveError.malformedBenchmark("Out-of-range frame index \(frameIdx) at row \(lineNo)")
            }
            guard frameIdx == expectedIndex else {
                throw OverdriveError.malformedBenchmark("Frame index continuity error at row \(lineNo): expected \(expectedIndex), got \(frameIdx)")
            }
            expectedIndex += 1

            let parsedFT = try parseFixedDecimalFrameTimeToken(rawFT, rowLineNo: lineNo)
            frameTimes.append(parsedFT.ms)
            perFrameHalfBoundsMs.append(parsedFT.halfUnitBoundMs)

            if let fCol = fgCol {
                let rawFG = row[fCol].trimmingCharacters(in: .whitespacesAndNewlines)
                guard !rawFG.isEmpty else {
                    throw OverdriveError.malformedBenchmark("Empty FSR3 Frame Generation value at CSV row \(lineNo)")
                }
                let parsedFG = try parseFixedDecimalFrameTimeToken(rawFG, rowLineNo: lineNo)
                let eqTol = parsedFT.halfUnitBoundMs + parsedFG.halfUnitBoundMs + 0.005
                if abs(parsedFG.ms - parsedFT.ms) <= eqTol {
                    fgEqualMatchCount += 1
                }
                let halfTol = parsedFT.halfUnitBoundMs + (2.0 * parsedFG.halfUnitBoundMs) + 0.015
                if abs((2.0 * parsedFG.ms) - parsedFT.ms) <= halfTol {
                    fgHalfMatchCount += 1
                }
            }
        }

        let n = frameTimes.count
        guard n >= minFrames else {
            throw OverdriveError.insufficientSamples("Benchmark has \(n) frames; minimum \(minFrames) required")
        }

        let totalMs = compensatedSum(frameTimes)
        let totalS = totalMs / 1000.0
        guard totalS.isFinite && totalS > 0 else {
            throw OverdriveError.invalidMeasurement("Non-finite or non-positive total benchmark duration")
        }

        let cumulativeRoundingBoundSeconds = compensatedSum(perFrameHalfBoundsMs) / 1000.0
        guard cumulativeRoundingBoundSeconds.isFinite && cumulativeRoundingBoundSeconds >= 0 else {
            throw OverdriveError.invalidMeasurement("Non-finite cumulative rounding bound")
        }

        let avgFPS = Double(n) / totalS
        let meanFT = totalMs / Double(n)
        let sqDiffs = frameTimes.map { ($0 - meanFT) * ($0 - meanFT) }
        let popVariance = compensatedSum(sqDiffs) / Double(n)
        let popStdDev = sqrt(popVariance)

        let sortedFT = frameTimes.sorted()
        let medianFT = try percentileSorted(sortedFT, percentile: 50.0)
        let p95FT = try percentileSorted(sortedFT, percentile: 95.0)
        let p99FT = try percentileSorted(sortedFT, percentile: 99.0)
        let p999FT = try percentileSorted(sortedFT, percentile: 99.9)

        let recP99 = 1000.0 / p99FT
        let recP999 = 1000.0 / p999FT

        let k1 = max(1, Int(ceil(0.01 * Double(n))))
        let slowest1Mean = compensatedSum(Array(sortedFT.suffix(k1))) / Double(k1)
        let slowest1FPS = 1000.0 / slowest1Mean

        let k01 = max(1, Int(ceil(0.001 * Double(n))))
        let slowest01Mean = compensatedSum(Array(sortedFT.suffix(k01))) / Double(k01)
        let slowest01FPS = 1000.0 / slowest01Mean

        let relThreshold = 2.0 * medianFT
        var slowCount = 0
        var longestRun = 0
        var currentRun = 0
        var clusterCount = 0
        for ft in frameTimes {
            if ft > relThreshold {
                slowCount += 1
                currentRun += 1
                if currentRun == 1 { clusterCount += 1 }
                if currentRun > longestRun { longestRun = currentRun }
            } else {
                currentRun = 0
            }
        }

        let minInstFPS = 1000.0 / sortedFT[sortedFT.count - 1]
        let maxInstFPS = 1000.0 / sortedFT[0]
        let slowPct = (Double(slowCount) / Double(n)) * 100.0

        let checkFinite = [
            avgFPS, meanFT, medianFT, p95FT, p99FT, p999FT,
            popVariance, popStdDev, recP99, slowest1FPS, recP999, slowest01FPS,
            minInstFPS, maxInstFPS, relThreshold, slowPct
        ]
        guard checkFinite.allSatisfy({ $0.isFinite }) else {
            throw OverdriveError.invalidMeasurement("Non-finite derived benchmark statistic")
        }

        let fgEqualRatio: Double? = fgCol != nil ? (Double(fgEqualMatchCount) / Double(n)) : nil
        let fgHalfRatio: Double? = fgCol != nil ? (Double(fgHalfMatchCount) / Double(n)) : nil
        let standaloneStatus: FrameGenerationStatus
        let standaloneGen: Int?
        let standalonePres: Int?
        let standalonePresFPS: Double?
        if let eqR = fgEqualRatio, let halfR = fgHalfRatio {
            if halfR >= 0.99 && eqR < 0.05 {
                standaloneStatus = .standaloneInferred2xUnverified
                standaloneGen = nil
                standalonePres = nil
                standalonePresFPS = nil
            } else if eqR >= 0.99 {
                standaloneStatus = .standaloneInferredDisabled
                standaloneGen = 0
                standalonePres = n
                standalonePresFPS = avgFPS
            } else {
                standaloneStatus = .unknownMetadataMissing
                standaloneGen = nil
                standalonePres = nil
                standalonePresFPS = nil
            }
        } else {
            standaloneStatus = .unknownMetadataMissing
            standaloneGen = nil
            standalonePres = nil
            standalonePresFPS = nil
        }

        let stats = BenchmarkFrameStatistics(
            frameCount: n,
            recordedFrameCount: n,
            renderedFrameCount: n,
            generatedFrameCount: standaloneGen,
            presentationFrameCount: standalonePres,
            totalDurationSeconds: totalS,
            averageFPS: avgFPS,
            renderedAverageFPS: avgFPS,
            presentationAverageFPS: standalonePresFPS,
            frameGenerationStatus: standaloneStatus,
            frameTimeMetricSemantics: "CSV 'Frame time (ms)' reflects interval per rendered frame (frame generation status unverified without summary.json).",
            fgColumnDetected: fgCol != nil,
            fgColumnHalfFrameTimeMatchRatio: fgHalfRatio,
            fgColumnEqualFrameTimeMatchRatio: fgEqualRatio,
            minFrameTimeMs: sortedFT[0],
            maxFrameTimeMs: sortedFT[sortedFT.count - 1],
            minInstantaneousReciprocalFPS: minInstFPS,
            maxInstantaneousReciprocalFPS: maxInstFPS,
            meanFrameTimeMs: meanFT,
            medianFrameTimeMs: medianFT,
            p95FrameTimeMs: p95FT,
            p99FrameTimeMs: p99FT,
            p999FrameTimeMs: p999FT,
            populationVarianceMs2: popVariance,
            populationStdDevMs: popStdDev,
            onePctLowFPSReciprocalP99: recP99,
            onePctLowFPSSlowest1PctMean: slowest1FPS,
            pointOnePctLowFPSReciprocalP999: recP999,
            pointOnePctLowFPSSlowest01PctMean: slowest01FPS,
            sufficientFor1PctLow: n >= 100,
            sufficientFor01PctLow: n >= 1000,
            relativeSlowThreshold2xMedianMs: relThreshold,
            framesAbove2xMedianCount: slowCount,
            framesAbove2xMedianPercent: slowPct,
            longestConsecutiveSlowFrames: longestRun,
            slowFrameClusterCount: clusterCount
        )
        return (stats, cumulativeRoundingBoundSeconds)
    }

    public static func parseSummaryJSON(text: String) throws -> CyberpunkSummaryMetadata {
        let rootVal = try StrictJSONParser.parse(text)
        guard case .object(let root) = rootVal else {
            throw OverdriveError.malformedBenchmark("Summary JSON root must be an object")
        }
        guard case .string(let rootType) = root["RootType"], rootType == "worldBenchmarkSummary" else {
            throw OverdriveError.unsupportedSchema("Unsupported or missing summary RootType")
        }
        guard case .object(let data) = root["Data"] else {
            throw OverdriveError.malformedBenchmark("Summary JSON missing 'Data' object")
        }

        func requirePositiveNumber(_ key: String) throws -> Double {
            guard let v = data[key] else {
                throw OverdriveError.malformedBenchmark("Summary missing required field '\(key)'")
            }
            let d: Double
            switch v {
            case .number(let x): d = x
            case .integer(let i): d = Double(i)
            default:
                throw OverdriveError.malformedBenchmark("Summary field '\(key)' must be numeric (booleans/strings rejected)")
            }
            guard d.isFinite && d > 0.0 else {
                throw OverdriveError.malformedBenchmark("Summary field '\(key)' must be finite and positive")
            }
            return d
        }

        func requirePositiveInt(_ key: String) throws -> Int64 {
            guard let v = data[key], case .integer(let i) = v, i > 0 else {
                throw OverdriveError.malformedBenchmark("Summary field '\(key)' must be a positive integer")
            }
            return i
        }

        func optionalString(_ key: String) -> String? {
            if case .string(let s) = data[key], !s.isEmpty { return s }
            return nil
        }
        func optionalInt(_ key: String) -> Int64? {
            if case .integer(let i) = data[key] { return i }
            return nil
        }
        func optionalBool(_ key: String) -> Bool? {
            if case .boolean(let b) = data[key] { return b }
            return nil
        }

        let avgFPS = try requirePositiveNumber("averageFps")
        let minFPS = try requirePositiveNumber("minFps")
        let maxFPS = try requirePositiveNumber("maxFps")
        let timeS = try requirePositiveNumber("time")
        let frameNum = try requirePositiveInt("frameNumber")

        guard minFPS <= avgFPS && avgFPS <= maxFPS else {
            throw OverdriveError.inconsistentBenchmark("Invalid summary FPS ordering: min=\(minFPS), avg=\(avgFPS), max=\(maxFPS)")
        }

        return CyberpunkSummaryMetadata(
            gameVersion: optionalString("gameVersion"),
            macProductName: optionalString("macProductName"),
            osVersion: optionalString("osVersion"),
            renderWidth: optionalInt("renderWidth"),
            renderHeight: optionalInt("renderHeight"),
            presetName: optionalString("presetName"),
            mfxEnabled: optionalBool("MFXEnabled"),
            fsr3FrameGenEnabled: optionalBool("FSR3FrameGenEnabled"),
            frameGenerationType: optionalInt("frameGenerationType"),
            dlssFrameGenEnabled: optionalBool("DLSSFrameGenEnabled"),
            dlssMultiFrameGenEnabled: optionalBool("DLSSMultiFrameGenEnabled"),
            xessFrameGenEnabled: optionalBool("XeSSFrameGenEnabled"),
            drsEnabled: optionalBool("DRSEnabled"),
            fpsClamp: optionalInt("fpsClamp"),
            gameReportedAverageFPS: avgFPS,
            gameReportedMinFPS: minFPS,
            gameReportedMaxFPS: maxFPS,
            gameReportedTimeSeconds: timeS,
            gameReportedFrameNumber: frameNum
        )
    }

    public static func analyzeDirectory(
        _ directoryPath: String,
        allowStandalone: Bool = false,
        minFrames: Int = 10
    ) throws -> BenchmarkAnalysisReport {
        let dirURL = URL(fileURLWithPath: directoryPath, isDirectory: true)
        let csvPath = dirURL.appendingPathComponent("frames.csv").path
        let sumPath = dirURL.appendingPathComponent("summary.json").path
        return try analyzeFiles(
            framesCSVPath: csvPath,
            summaryJSONPath: FileManager.default.fileExists(atPath: sumPath) ? sumPath : nil,
            allowStandalone: allowStandalone,
            minFrames: minFrames
        )
    }

    public static func analyzeFiles(
        framesCSVPath: String,
        summaryJSONPath: String?,
        allowStandalone: Bool = false,
        minFrames: Int = 10
    ) throws -> BenchmarkAnalysisReport {
        let csvRead = try FileStabilityChecker.readStableUTF8(atPath: framesCSVPath, maxBytes: maxCSVBytes)
        let (stats, perTokenRoundingBoundS) = try parseFramesCSV(text: csvRead.text, minFrames: minFrames)

        guard let sumPath = summaryJSONPath else {
            guard allowStandalone else {
                throw OverdriveError.incompleteBenchmark("summary.json is missing; pass --allow-standalone to inspect unverified CSV")
            }
            let csvPost = try FileStabilityChecker.statRegularPath(atPath: framesCSVPath)
            guard csvPost == csvRead.metadata else {
                throw OverdriveError.fileChangedDuringParsing("frames.csv changed during standalone analysis")
            }
            return BenchmarkAnalysisReport(
                schemaVersion: OverdriveVersion.benchmarkSchemaVersion,
                gameId: "cyberpunk2077",
                completenessStatus: .validStandaloneUnverified,
                durationToleranceSeconds: nil,
                durationDiffSeconds: nil,
                fpsTolerance: nil,
                fpsDiff: nil,
                frameStats: stats,
                summaryMetadata: nil,
                methodologyNotes: [
                    "Standalone CSV parsed without summary.json; marked unverified.",
                    "Average FPS computed as frame_count / total_duration_s."
                ]
            )
        }

        let sumRead = try FileStabilityChecker.readStableUTF8(atPath: sumPath, maxBytes: maxJSONBytes)
        let summary = try parseSummaryJSON(text: sumRead.text)

        let nCSV = Int64(stats.frameCount)
        let nSummary = summary.gameReportedFrameNumber
        let anyUnsupportedFG = (summary.dlssFrameGenEnabled == true) ||
            (summary.dlssMultiFrameGenEnabled == true) ||
            (summary.xessFrameGenEnabled == true)

        let resolvedStatus: FrameGenerationStatus
        let resolvedGenCount: Int?
        let resolvedPresCount: Int
        let resolvedPresFPS: Double
        let resolvedSemantics: String

        if summary.fsr3FrameGenEnabled == true {
            guard summary.frameGenerationType == 1 && !anyUnsupportedFG else {
                throw OverdriveError.inconsistentBenchmark(
                    "FSR3 Frame Generation 2x accounting requires explicit frameGenerationType == 1 without conflicting FG flags (got frameGenerationType=\(String(describing: summary.frameGenerationType)))"
                )
            }
            guard stats.fgColumnDetected else {
                throw OverdriveError.inconsistentBenchmark(
                    "FSR3 Frame Generation enabled in summary.json, but CSV lacks verified 'FSR3 Frame Generation (ms)' column"
                )
            }
            guard nSummary == 2 * nCSV else {
                throw OverdriveError.inconsistentBenchmark(
                    "FSR3 Frame Generation 2:1 accounting mismatch: CSV recorded/rendered=\(nCSV) vs summary.frameNumber=\(nSummary) (expected \(2 * nCSV))"
                )
            }
            let halfRatio = stats.fgColumnHalfFrameTimeMatchRatio ?? 0.0
            guard halfRatio >= 0.99 else {
                throw OverdriveError.inconsistentBenchmark(
                    String(format: "FSR3 Frame Generation column mismatch: expected 2:1 timing in 'FSR3 Frame Generation (ms)' (match_ratio=%.4f)", halfRatio)
                )
            }
            resolvedStatus = .fsr3Enabled2x
            resolvedGenCount = Int(nSummary - nCSV)
            resolvedPresCount = Int(nSummary)
            resolvedPresFPS = Double(nSummary) / stats.totalDurationSeconds
            resolvedSemantics = "rendered_frame_interval_ms (CSV 'Frame time (ms)' = 1 rendered frame + paired generated slot; 'FSR3 Frame Generation (ms)' = presented slot = Frame time / 2; summary.frameNumber includes 2x generated frames)"
        } else if summary.fsr3FrameGenEnabled == false && (summary.frameGenerationType == nil || summary.frameGenerationType == 0) && !anyUnsupportedFG {
            guard nSummary == nCSV else {
                throw OverdriveError.inconsistentBenchmark(
                    "Frame count mismatch with frame generation disabled: CSV=\(nCSV) vs summary.frameNumber=\(nSummary)"
                )
            }
            if stats.fgColumnDetected {
                let eqRatio = stats.fgColumnEqualFrameTimeMatchRatio ?? 0.0
                guard eqRatio >= 0.99 else {
                    throw OverdriveError.inconsistentBenchmark(
                        String(format: "CSV 'FSR3 Frame Generation (ms)' diverges from 'Frame time (ms)' while summary reports FSR3FrameGenEnabled=false (eq_ratio=%.4f)", eqRatio)
                    )
                }
            }
            resolvedStatus = .disabled
            resolvedGenCount = 0
            resolvedPresCount = Int(nCSV)
            resolvedPresFPS = stats.averageFPS
            resolvedSemantics = "rendered_equals_presented_no_frame_generation (1:1 rendered/presented frames)"
        } else {
            // Missing frame-generation metadata or unsupported multi-frame-gen variant: require exact 1:1 match cleanly
            guard !anyUnsupportedFG else {
                throw OverdriveError.unsupportedSchema("Unsupported frame generation mode (DLSS/XeSS/Multi-Frame-Gen) without verified accounting model")
            }
            guard nSummary == nCSV else {
                throw OverdriveError.inconsistentBenchmark(
                    "Frame count mismatch without verified frame-generation metadata: CSV=\(nCSV) vs summary.frameNumber=\(nSummary)"
                )
            }
            if stats.fgColumnDetected, let halfR = stats.fgColumnHalfFrameTimeMatchRatio, let eqR = stats.fgColumnEqualFrameTimeMatchRatio,
               halfR >= 0.99 && eqR < 0.05 {
                throw OverdriveError.inconsistentBenchmark(
                    "CSV 'FSR3 Frame Generation (ms)' indicates 2x generation while summary metadata omits frame-generation state"
                )
            }
            resolvedStatus = .unknownMetadataMissing
            resolvedGenCount = nil
            resolvedPresCount = Int(nCSV)
            resolvedPresFPS = stats.averageFPS
            resolvedSemantics = "frame_generation_metadata_missing (verified 1:1 count equality between CSV and summary.frameNumber)"
        }

        let resolvedStats = stats.withVerifiedFrameGeneration(
            status: resolvedStatus,
            generatedFrameCount: resolvedGenCount,
            presentationFrameCount: resolvedPresCount,
            presentationAverageFPS: resolvedPresFPS,
            semantics: resolvedSemantics
        )

        let durationTolS = perTokenRoundingBoundS + floatAccumulationMarginSeconds
        let durDiffS = abs(resolvedStats.totalDurationSeconds - summary.gameReportedTimeSeconds)

        guard durDiffS <= durationTolS else {
            throw OverdriveError.inconsistentBenchmark(
                String(format: "Duration mismatch (%.6fs) exceeds per-token rounding bound + float margin (%.6fs)", durDiffS, durationTolS)
            )
        }

        let fpsTol = resolvedPresFPS * (durationTolS / resolvedStats.totalDurationSeconds) + 0.001
        let fpsDiff = abs(resolvedPresFPS - summary.gameReportedAverageFPS)

        guard fpsDiff <= fpsTol else {
            throw OverdriveError.inconsistentBenchmark(
                String(format: "Average FPS mismatch (presentation %.6f vs summary %.6f) exceeds propagated tolerance (%.6f)", resolvedPresFPS, summary.gameReportedAverageFPS, fpsTol)
            )
        }

        // Revalidate both benchmark artifacts immediately before returning completeVerified
        let csvRecheck = try FileStabilityChecker.statRegularPath(atPath: framesCSVPath)
        let sumRecheck = try FileStabilityChecker.statRegularPath(atPath: sumPath)
        guard csvRecheck == csvRead.metadata && sumRecheck == sumRead.metadata else {
            throw OverdriveError.fileChangedDuringParsing("Benchmark artifact modified before completion verification")
        }

        return BenchmarkAnalysisReport(
            schemaVersion: OverdriveVersion.benchmarkSchemaVersion,
            gameId: "cyberpunk2077",
            completenessStatus: .completeVerified,
            durationToleranceSeconds: durationTolS,
            durationDiffSeconds: durDiffS,
            fpsTolerance: fpsTol,
            fpsDiff: fpsDiff,
            frameStats: resolvedStats,
            summaryMetadata: summary,
            methodologyNotes: [
                "Rendered Average FPS = rendered_frame_count / total_duration_s; Presentation Average FPS = presentation_frame_count / total_duration_s.",
                "When FSR3 Frame Generation is verified enabled (2:1), summary.frameNumber and summary.averageFps report presented frames, whereas CSV 'Frame time (ms)' logs per-rendered-frame cycle intervals summing to benchmark duration.",
                "Duration tolerance sums per-frame half-ULP decimal precision plus 0.1 ms float accumulation margin.",
                "Percentiles use linear interpolation rank = (N - 1) * p.",
                "Game-reported minFps/maxFps differ from single-frame reciprocals; aggregation method in game binary is unknown and kept distinct.",
                "2x-median slow frame threshold is a heuristic, not a direct measure of perceptible stutter."
            ]
        )
    }
}
