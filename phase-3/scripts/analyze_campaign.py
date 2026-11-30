#!/usr/bin/env python3
"""
OVERDRIVE Phase 3 — Campaign Statistical Analyzer (E3-02 & multi-trial campaigns).

Evaluates all preserved trials under phase-3/experiments/<EXP_ID>/trials/*:
- Preserves ALL invalid/aborted/interrupted trials with explicit exclusion reasons.
- Separates Rendered FPS from Presentation FPS (with FSR3 Frame Generation accounting).
- Reports 1% low FPS (slowest 1% mean & reciprocal P99), P95 & P99 frame times,
  run-level variation (median, mean, sample stddev, IQR, min, max),
  Coefficient of Variation (CV% = 100 * s / mean), and practical noise floor.
"""

from __future__ import annotations

import argparse
import json
import math
import os
import sys
from typing import Any, Dict, List, Optional, Sequence

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PHASE3_DIR = os.path.dirname(SCRIPT_DIR)
HARNESS_DIR = os.path.join(PHASE3_DIR, "harness")
sys.path.insert(0, HARNESS_DIR)

import overdrive_experiment as ox


def run_variation_stats(values: Sequence[float]) -> Dict[str, Any]:
    n = len(values)
    if n == 0:
        raise ValueError("Cannot compute variation stats on empty list")
    base = ox.summary_stats(values)
    mean_v = base["mean"]
    if n >= 2:
        var_s = sum((float(x) - mean_v) ** 2 for x in values) / float(n - 1)
        sd_s = math.sqrt(var_s)
        cv_pct = (sd_s / mean_v) * 100.0 if abs(mean_v) > 1e-12 else None
    else:
        sd_s = None
        cv_pct = None

    med_v = base["median"]
    max_dev = max(abs(float(x) - med_v) for x in values)
    max_dev_pct = (max_dev / abs(med_v) * 100.0) if abs(med_v) > 1e-12 else None
    range_abs = base["max"] - base["min"]
    range_pct = (range_abs / abs(med_v) * 100.0) if abs(med_v) > 1e-12 else None

    return {
        **base,
        "sample_stddev": sd_s,
        "cv_pct": cv_pct,
        "range_abs": range_abs,
        "range_pct_of_median": range_pct,
        "max_abs_dev_from_median": max_dev,
        "practical_noise_floor_pct": (2.0 * cv_pct) if cv_pct is not None else max_dev_pct,
    }


def analyze_campaign(experiment_id: str, experiments_root: str) -> Dict[str, Any]:
    exp_dir = os.path.join(experiments_root, experiment_id)
    trials_dir = os.path.join(exp_dir, "trials")
    valid_trials: List[Dict[str, Any]] = []
    excluded_trials: List[Dict[str, Any]] = []

    if os.path.isdir(trials_dir):
        for tname in sorted(ox.safe_listdir(trials_dir)):
            tpath = os.path.join(trials_dir, tname)
            if not os.path.isdir(tpath):
                continue
            rec_path = os.path.join(tpath, "trial_record.json")
            an_path = os.path.join(tpath, "trial_analysis.json")
            if os.path.isfile(rec_path):
                rec = json.loads(ox.safe_read_text(rec_path, encoding="utf-8"))
            else:
                rec = {"trial_id": tname, "state": "UNKNOWN"}
            state = rec.get("state")

            if not os.path.isfile(an_path):
                excluded_trials.append({
                    "trial_id": tname,
                    "state": state,
                    "exclusion_reason": rec.get("invalidation_reason") or f"missing_trial_analysis (state={state})",
                })
                continue

            an = json.loads(ox.safe_read_text(an_path, encoding="utf-8"))
            bench = an.get("benchmark_parse") or {}
            cfg = an.get("config_status") or {}
            t_sync = an.get("telemetry_sync") or {}

            is_valid = (
                state == "COMPLETE"
                and bench.get("completeness_status") == "complete_verified"
                and cfg.get("config_immutable") is True
                and not t_sync.get("pid_changed_during_window", False)
                and not an.get("telemetry_invalidated", False)
            )
            if not is_valid:
                excluded_trials.append({
                    "trial_id": tname,
                    "state": state,
                    "exclusion_reason": rec.get("invalidation_reason") or an.get("invalidation_reason") or "validation_gate_failed",
                    "completeness_status": bench.get("completeness_status"),
                    "config_immutable": cfg.get("config_immutable"),
                })
                continue

            fs = bench["frame_stats"]
            sm = bench.get("summary_metadata") or {}
            pwr = an.get("power_summary") or {}
            valid_trials.append({
                "trial_id": tname,
                "state": state,
                "config_sha256": cfg.get("pre_canonical_sha256"),
                "recorded_frame_count": fs["recorded_frame_count"],
                "rendered_frame_count": fs["rendered_frame_count"],
                "generated_frame_count": fs.get("generated_frame_count"),
                "presentation_frame_count": fs.get("presentation_frame_count"),
                "frame_generation_status": fs.get("frame_generation_status"),
                "total_duration_s": fs["total_duration_s"],
                "rendered_avg_fps": fs["rendered_avg_fps"],
                "presentation_avg_fps": fs.get("presentation_avg_fps"),
                "game_reported_avg_fps": sm.get("game_reported_average_fps"),
                "game_reported_min_fps": sm.get("game_reported_min_fps"),
                "game_reported_max_fps": sm.get("game_reported_max_fps"),
                "one_pct_low_fps_slowest_1pct_mean": fs["one_pct_low_fps_slowest_1pct_mean"],
                "one_pct_low_fps_reciprocal_p99": fs["one_pct_low_fps_reciprocal_p99"],
                "median_frame_time_ms": fs["median_frame_time_ms"],
                "p95_frame_time_ms": fs["p95_frame_time_ms"],
                "p99_frame_time_ms": fs["p99_frame_time_ms"],
                "population_stddev_ms": fs["population_stddev_ms"],
                "frames_above_2x_median_count": fs["frames_above_2x_median_count"],
                "telemetry_thermal_states": t_sync.get("thermal_states_during", []),
                "telemetry_missed_deadlines": t_sync.get("missed_deadlines_during", 0),
                "window_is_estimate": an.get("window_is_estimate", True),
                "cpu_mean_w": pwr.get("cpu_mean_w"),
                "gpu_mean_w": pwr.get("gpu_mean_w"),
                "combined_cpu_gpu_mean_w": pwr.get("combined_cpu_gpu_mean_w"),
                "cpu_gpu_j_per_rendered_frame_estimate": pwr.get("cpu_gpu_j_per_rendered_frame_estimate"),
                "cpu_gpu_j_per_presented_frame_estimate": pwr.get("cpu_gpu_j_per_presented_frame_estimate"),
            })

    summary_metrics: Dict[str, Any] = {}
    if valid_trials:
        keys = [
            "rendered_avg_fps",
            "presentation_avg_fps",
            "one_pct_low_fps_slowest_1pct_mean",
            "median_frame_time_ms",
            "p95_frame_time_ms",
            "p99_frame_time_ms",
            "population_stddev_ms",
            "total_duration_s",
            "cpu_mean_w",
            "gpu_mean_w",
            "combined_cpu_gpu_mean_w",
            "cpu_gpu_j_per_rendered_frame_estimate",
            "cpu_gpu_j_per_presented_frame_estimate",
        ]
        for k in keys:
            vals = [float(t[k]) for t in valid_trials if t.get(k) is not None]
            if vals:
                summary_metrics[k] = run_variation_stats(vals)

    noise_floor = None
    if valid_trials and "rendered_avg_fps" in summary_metrics:
        rfps = summary_metrics["rendered_avg_fps"]
        pfps = summary_metrics.get("presentation_avg_fps")
        low1 = summary_metrics.get("one_pct_low_fps_slowest_1pct_mean")
        p99 = summary_metrics.get("p99_frame_time_ms")
        noise_floor = {
            "rendered_avg_fps_cv_pct": rfps.get("cv_pct"),
            "rendered_avg_fps_2sigma_floor_pct": rfps.get("practical_noise_floor_pct"),
            "rendered_avg_fps_range_pct": rfps.get("range_pct_of_median"),
            "presentation_avg_fps_cv_pct": pfps.get("cv_pct") if pfps else None,
            "one_pct_low_fps_cv_pct": low1.get("cv_pct") if low1 else None,
            "p99_frame_time_ms_cv_pct": p99.get("cv_pct") if p99 else None,
            "interpretation": (
                "Any candidate effect smaller than 2*CV% (or observed min-max range %) on the reference M5 target "
                "lies within baseline run-to-run variance and should not be claimed as a genuine improvement."
            ),
        }

    return {
        "experiment_id": experiment_id,
        "analyzed_at_utc": ox.utc_now_iso(),
        "valid_trial_count": len(valid_trials),
        "excluded_trial_count": len(excluded_trials),
        "valid_trials": valid_trials,
        "excluded_trials": excluded_trials,
        "aggregate_metrics": summary_metrics,
        "practical_noise_floor": noise_floor,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description="Analyze multi-trial OVERDRIVE Phase 3 campaign.")
    parser.add_argument("--experiment-id", required=True)
    parser.add_argument("--experiments-root", default=os.path.join(PHASE3_DIR, "experiments"))
    parser.add_argument("--out-json", required=False)
    args = parser.parse_args()

    res = analyze_campaign(args.experiment_id, args.experiments_root)
    out_path = args.out_json or os.path.join(args.experiments_root, args.experiment_id, f"{args.experiment_id.lower()}_campaign_summary.json")
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(res, f, indent=2)
    print(f"Campaign summary written to {out_path} (valid={res['valid_trial_count']}, excluded={res['excluded_trial_count']})")


if __name__ == "__main__":
    main()
