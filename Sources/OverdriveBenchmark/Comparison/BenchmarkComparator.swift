import Foundation
import OverdriveCore

public enum ComparisonCategory: String, Codable, Sendable, CaseIterable {
    case equivalentVisualQuality = "category_a_equivalent_visual_quality"
    case equivalentPerformance = "category_b_equivalent_performance"
    case qualityPerformanceTradeoff = "category_c_quality_performance_tradeoff"
    case frameRateEfficiency = "category_d_frame_rate_efficiency"
    case descriptiveOnly = "descriptive_only"
}

public enum ComparabilityLevel: String, Codable, Sendable, Equatable {
    case comparable = "comparable"
    case partiallyComparable = "partially_comparable"
    case descriptiveOnly = "descriptive_only"
    case incompatible = "incompatible"
}

public struct MetricDelta: Codable, Sendable, Equatable {
    public let metric: String
    public let baselineValue: Double?
    public let candidateValue: Double?
    public let absoluteDelta: Double?
    public let relativeDeltaPercent: Double?
    public let favorableDirection: String
    public let interpretation: String

    enum CodingKeys: String, CodingKey {
        case metric
        case baselineValue = "baseline_value"
        case candidateValue = "candidate_value"
        case absoluteDelta = "absolute_delta"
        case relativeDeltaPercent = "relative_delta_percent"
        case favorableDirection = "favorable_direction"
        case interpretation
    }
}

public struct BenchmarkComparisonReport: Codable, Sendable, Equatable {
    public let schemaVersion: String
    public let category: ComparisonCategory
    public let comparability: ComparabilityLevel
    public let warnings: [String]
    public let deltas: [MetricDelta]
    public let limitations: [String]

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case category
        case comparability
        case warnings
        case deltas
        case limitations
    }
}

public enum BenchmarkComparator {
    public static func compare(
        baseline: BenchmarkAnalysisReport,
        candidate: BenchmarkAnalysisReport,
        category: ComparisonCategory = .descriptiveOnly,
        baselinePreConfig: CyberpunkConfigSnapshot? = nil,
        baselinePostConfig: CyberpunkConfigSnapshot? = nil,
        candidatePreConfig: CyberpunkConfigSnapshot? = nil,
        candidatePostConfig: CyberpunkConfigSnapshot? = nil
    ) throws -> BenchmarkComparisonReport {
        guard baseline.gameId == candidate.gameId else {
            throw OverdriveError.inconsistentBenchmark("Cannot compare benchmarks from different games (\(baseline.gameId) vs \(candidate.gameId))")
        }
        guard baseline.completenessStatus == .completeVerified && candidate.completenessStatus == .completeVerified else {
            throw OverdriveError.incompleteBenchmark("Both baseline and candidate benchmarks must be complete_verified for comparison")
        }

        var warnings: [String] = []
        var comparability: ComparabilityLevel = .comparable

        func downgrade(_ target: ComparabilityLevel) {
            let order: [ComparabilityLevel: Int] = [
                .comparable: 0,
                .partiallyComparable: 1,
                .descriptiveOnly: 2,
                .incompatible: 3
            ]
            if (order[target] ?? 0) > (order[comparability] ?? 0) {
                comparability = target
            }
        }

        func checkControl<T: Equatable>(
            _ label: String,
            _ a: T?,
            _ b: T?,
            mismatchDowngrade: ComparabilityLevel,
            missingDowngrade: ComparabilityLevel = .descriptiveOnly
        ) {
            guard let va = a, let vb = b else {
                // Equal nil values MUST NOT establish matching experimental controls
                warnings.append("missing_essential_metadata(\(label))")
                downgrade(missingDowngrade)
                return
            }
            if va != vb {
                warnings.append("\(label)_differs (\(va) vs \(vb))")
                downgrade(mismatchDowngrade)
            }
        }

        if let bSum = baseline.summaryMetadata, let cSum = candidate.summaryMetadata {
            checkControl("game_version", bSum.gameVersion, cSum.gameVersion, mismatchDowngrade: .partiallyComparable)
            checkControl("mac_product_name", bSum.macProductName, cSum.macProductName, mismatchDowngrade: .incompatible)
            checkControl("os_version", bSum.osVersion, cSum.osVersion, mismatchDowngrade: .partiallyComparable)
            checkControl("render_width", bSum.renderWidth, cSum.renderWidth,
                         mismatchDowngrade: category == .equivalentVisualQuality ? .incompatible : .partiallyComparable)
            checkControl("render_height", bSum.renderHeight, cSum.renderHeight,
                         mismatchDowngrade: category == .equivalentVisualQuality ? .incompatible : .partiallyComparable)
            checkControl("preset_name", bSum.presetName, cSum.presetName,
                         mismatchDowngrade: category == .equivalentVisualQuality ? .incompatible : .partiallyComparable)
            checkControl("mfx_enabled", bSum.mfxEnabled, cSum.mfxEnabled,
                         mismatchDowngrade: category == .equivalentVisualQuality ? .incompatible : .partiallyComparable)
            checkControl("fsr3_frame_gen_enabled", bSum.fsr3FrameGenEnabled, cSum.fsr3FrameGenEnabled,
                         mismatchDowngrade: category == .equivalentVisualQuality ? .incompatible : .partiallyComparable)
            checkControl("drs_enabled", bSum.drsEnabled, cSum.drsEnabled,
                         mismatchDowngrade: category == .equivalentVisualQuality ? .incompatible : .partiallyComparable)
            checkControl("fps_clamp", bSum.fpsClamp, cSum.fpsClamp,
                         mismatchDowngrade: category == .equivalentVisualQuality ? .incompatible : .partiallyComparable)
        } else {
            warnings.append("missing_summary_metadata")
            downgrade(.descriptiveOnly)
        }

        if let bPre = baselinePreConfig, let bPost = baselinePostConfig,
           bPre.canonicalSettingsSHA256 != bPost.canonicalSettingsSHA256 {
            let diffs = CyberpunkConfigSnapshot.diff(from: bPre, to: bPost)
                .map { "\($0.groupName)/\($0.optionName)" }.joined(separator: ",")
            warnings.append("baseline_config_mutated_mid_run(\(diffs))")
            downgrade(.incompatible)
        }
        if let cPre = candidatePreConfig, let cPost = candidatePostConfig,
           cPre.canonicalSettingsSHA256 != cPost.canonicalSettingsSHA256 {
            let diffs = CyberpunkConfigSnapshot.diff(from: cPre, to: cPost)
                .map { "\($0.groupName)/\($0.optionName)" }.joined(separator: ",")
            warnings.append("candidate_config_mutated_mid_run(\(diffs))")
            downgrade(.incompatible)
        }

        if let bPre = baselinePreConfig, let cPre = candidatePreConfig {
            if bPre.canonicalSettingsSHA256 != cPre.canonicalSettingsSHA256 {
                let diffs = CyberpunkConfigSnapshot.diff(from: bPre, to: cPre)
                let diffDesc = diffs.prefix(12).map { "\($0.groupName)/\($0.optionName): \($0.baselineValue ?? "nil")->\($0.candidateValue ?? "nil")" }.joined(separator: "; ")
                warnings.append("config_snapshot_differs(\(diffDesc))")
                if category == .equivalentVisualQuality {
                    downgrade(.incompatible)
                } else {
                    downgrade(.partiallyComparable)
                }
            }
        } else if category == .equivalentVisualQuality {
            warnings.append("missing_config_snapshot_verification")
            downgrade(.partiallyComparable)
        }

        if category == .descriptiveOnly && comparability == .comparable {
            comparability = .descriptiveOnly
        }
        warnings.append("two_runs_do_not_establish_statistical_significance")

        func makeDelta(name: String, base: Double?, cand: Double?, higherIsBetter: Bool) -> MetricDelta {
            guard let b = base, let c = cand, b.isFinite, c.isFinite else {
                return MetricDelta(
                    metric: name,
                    baselineValue: base,
                    candidateValue: cand,
                    absoluteDelta: nil,
                    relativeDeltaPercent: nil,
                    favorableDirection: higherIsBetter ? "higher" : "lower",
                    interpretation: "unavailable"
                )
            }
            let diff = c - b
            let rel: Double? = abs(b) > 1e-12 ? (diff / b) * 100.0 : nil
            let interp: String
            if abs(diff) <= 1e-9 {
                interp = "unchanged"
            } else if higherIsBetter {
                interp = diff > 0 ? "higher_favorable" : "lower_unfavorable"
            } else {
                interp = diff < 0 ? "lower_favorable" : "higher_unfavorable"
            }
            return MetricDelta(
                metric: name,
                baselineValue: b,
                candidateValue: c,
                absoluteDelta: diff,
                relativeDeltaPercent: rel,
                favorableDirection: higherIsBetter ? "higher" : "lower",
                interpretation: interp
            )
        }

        let b = baseline.frameStats
        let c = candidate.frameStats
        let deltas: [MetricDelta] = [
            makeDelta(name: "avg_fps", base: b.averageFPS, cand: c.averageFPS, higherIsBetter: true),
            makeDelta(name: "median_frame_time_ms", base: b.medianFrameTimeMs, cand: c.medianFrameTimeMs, higherIsBetter: false),
            makeDelta(name: "p95_frame_time_ms", base: b.p95FrameTimeMs, cand: c.p95FrameTimeMs, higherIsBetter: false),
            makeDelta(name: "p99_frame_time_ms", base: b.p99FrameTimeMs, cand: c.p99FrameTimeMs, higherIsBetter: false),
            makeDelta(name: "p999_frame_time_ms", base: b.p999FrameTimeMs, cand: c.p999FrameTimeMs, higherIsBetter: false),
            makeDelta(name: "one_pct_low_fps_slowest_1pct_mean", base: b.onePctLowFPSSlowest1PctMean, cand: c.onePctLowFPSSlowest1PctMean, higherIsBetter: true),
            makeDelta(
                name: "point_one_pct_low_fps_slowest_01pct_mean",
                base: b.sufficientFor01PctLow ? b.pointOnePctLowFPSSlowest01PctMean : nil,
                cand: c.sufficientFor01PctLow ? c.pointOnePctLowFPSSlowest01PctMean : nil,
                higherIsBetter: true
            ),
            makeDelta(name: "population_stddev_ms", base: b.populationStdDevMs, cand: c.populationStdDevMs, higherIsBetter: false),
            makeDelta(name: "frames_above_2x_median_count", base: Double(b.framesAbove2xMedianCount), cand: Double(c.framesAbove2xMedianCount), higherIsBetter: false)
        ]

        return BenchmarkComparisonReport(
            schemaVersion: OverdriveVersion.benchmarkSchemaVersion,
            category: category,
            comparability: comparability,
            warnings: warnings,
            deltas: deltas,
            limitations: [
                "Descriptive comparison of two supplied runs; no statistical significance or causal optimization claim.",
                "Energy-per-frame is excluded until active gaming power telemetry is calibrated."
            ]
        )
    }
}
