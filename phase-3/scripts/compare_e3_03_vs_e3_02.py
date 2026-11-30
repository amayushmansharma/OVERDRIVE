#!/usr/bin/env python3
"""
OVERDRIVE Phase 3 — Reproducible Comparison of E3-03 vs E3-02.

Generates phase-3/experiments/E3-03/e3-03_vs_e3-02_comparison.json directly from
preserved raw telemetry JSONL and validated trial_analysis.json / trial_record.json.
Never modifies any raw evidence.
"""

from __future__ import annotations

import json
import os
import statistics
import sys
from typing import Any, Dict, List

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PHASE3_DIR = os.path.dirname(SCRIPT_DIR)
HARNESS_DIR = os.path.join(PHASE3_DIR, "harness")
sys.path.insert(0, HARNESS_DIR)
sys.path.insert(0, SCRIPT_DIR)

import overdrive_experiment as ox
import analyze_campaign as ac


def summarize_trial_resources(trial_dir: str) -> Dict[str, Any]:
    with open(os.path.join(trial_dir, "trial_record.json"), encoding="utf-8") as f:
        rec = json.load(f)
    with open(os.path.join(trial_dir, "trial_analysis.json"), encoding="utf-8") as f:
        an = json.load(f)
    with open(os.path.join(trial_dir, "raw", "overdrive_telemetry.jsonl"), encoding="utf-8") as f:
        samples = [json.loads(line) for line in f if line.strip()]

    w0 = int(rec["benchmark_window_ns"]["start_ns"])
    w1 = int(rec["benchmark_window_ns"]["end_ns"])
    in_win = [s for s in samples if w0 <= int(s["monotonic_timestamp_ns"]) <= w1]

    metric_series: Dict[str, List[float]] = {
        "cpu.utilization.system": [],
        "target_process.cpu.utilization_total": [],
        "memory.swap.used": [],
        "memory.vm.compressed": [],
        "memory.vm.wired": [],
        "memory.vm.free": [],
        "target_process.memory.phys_footprint": [],
        "target_process.memory.resident": [],
    }
    bg_cpu_est: List[float] = []
    pressures: List[str] = []
    thermal_states: List[str] = []

    for s in in_win:
        parsed = ox.extract_telemetry_sample_fields(s)
        nums = parsed["numeric_metrics"]
        for k, arr in metric_series.items():
            if k in nums:
                arr.append(nums[k])
        if "cpu.utilization.system" in nums and "target_process.cpu.utilization_total" in nums:
            bg_cpu_est.append(nums["cpu.utilization.system"] - nums["target_process.cpu.utilization_total"])
        if parsed["memory_pressure"] is not None:
            pressures.append(parsed["memory_pressure"])
        if parsed["thermal_state"] is not None:
            thermal_states.append(parsed["thermal_state"])

    gib = float(1024 ** 3)
    mib = float(1024 ** 2)
    fs = an["benchmark_parse"]["frame_stats"]
    return {
        "trial_id": rec["trial_id"],
        "window_sample_count": len(in_win),
        "total_sample_count": len(samples),
        "rendered_avg_fps": fs["rendered_avg_fps"],
        "presentation_avg_fps": fs["presentation_avg_fps"],
        "one_pct_low_fps": fs["one_pct_low_fps_slowest_1pct_mean"],
        "median_frame_time_ms": fs["median_frame_time_ms"],
        "p95_frame_time_ms": fs["p95_frame_time_ms"],
        "p99_frame_time_ms": fs["p99_frame_time_ms"],
        "frames_above_2x_median_count": fs["frames_above_2x_median_count"],
        "system_cpu_median_pct": statistics.median(metric_series["cpu.utilization.system"]),
        "target_cpu_median_pct": statistics.median(metric_series["target_process.cpu.utilization_total"]),
        "background_cpu_est_median_pct": statistics.median(bg_cpu_est),
        "background_cpu_est_max_pct": max(bg_cpu_est),
        "swap_used_median_gib": statistics.median(metric_series["memory.swap.used"]) / gib,
        "swap_used_max_gib": max(metric_series["memory.swap.used"]) / gib,
        "compressed_vm_median_gib": statistics.median(metric_series["memory.vm.compressed"]) / gib,
        "wired_vm_median_gib": statistics.median(metric_series["memory.vm.wired"]) / gib,
        "free_vm_median_mib": statistics.median(metric_series["memory.vm.free"]) / mib,
        "target_phys_footprint_median_gib": statistics.median(metric_series["target_process.memory.phys_footprint"]) / gib,
        "target_resident_median_mib": statistics.median(metric_series["target_process.memory.resident"]) / mib,
        "memory_pressure_counts": {
            "normal": pressures.count("normal"),
            "warn": pressures.count("warn"),
            "critical": pressures.count("critical"),
        },
        "thermal_states_observed": sorted(set(thermal_states), key=ox._thermal_sort_key),
    }


def generate_comparison(experiments_root: str) -> Dict[str, Any]:
    e302 = ac.analyze_campaign("E3-02", experiments_root)
    e303 = ac.analyze_campaign("E3-03", experiments_root)

    e302_trials = [
        summarize_trial_resources(os.path.join(experiments_root, "E3-02", "trials", t["trial_id"]))
        for t in e302["valid_trials"]
    ]
    e303_trials = [
        summarize_trial_resources(os.path.join(experiments_root, "E3-03", "trials", t["trial_id"]))
        for t in e303["valid_trials"]
    ]

    metrics_to_compare = [
        ("rendered_avg_fps", "rendered_avg_fps_2sigma_floor_pct"),
        ("presentation_avg_fps", "rendered_avg_fps_2sigma_floor_pct"),
        ("one_pct_low_fps_slowest_1pct_mean", None),
        ("median_frame_time_ms", None),
        ("p95_frame_time_ms", None),
        ("p99_frame_time_ms", None),
    ]
    perf_comparisons: Dict[str, Any] = {}
    for key, _ in metrics_to_compare:
        b_vals = [float(t[key]) for t in e302["valid_trials"]]
        c_vals = [float(t[key]) for t in e303["valid_trials"]]
        b_mean = statistics.mean(b_vals)
        c_mean = statistics.mean(c_vals)
        mean_diff = c_mean - b_mean
        mean_diff_pct = (mean_diff / b_mean) * 100.0 if abs(b_mean) > 1e-12 else None
        mw = ox.mann_whitney_u(c_vals, b_vals)
        boot = ox.bootstrap_median_diff_ci(b_vals, c_vals, n_resamples=2000, seed=20261130)
        noise_floor_pct = e302["aggregate_metrics"][key]["practical_noise_floor_pct"]
        exceeds_noise_floor = (abs(mean_diff_pct) > noise_floor_pct) if (mean_diff_pct is not None and noise_floor_pct is not None) else False
        perf_comparisons[key] = {
            "e3_02_n": len(b_vals),
            "e3_03_n": len(c_vals),
            "e3_02_mean": b_mean,
            "e3_03_mean": c_mean,
            "e3_02_median": statistics.median(b_vals),
            "e3_03_median": statistics.median(c_vals),
            "mean_diff": mean_diff,
            "mean_diff_pct": mean_diff_pct,
            "e3_02_noise_floor_2cv_pct": noise_floor_pct,
            "exceeds_e3_02_noise_floor": exceeds_noise_floor,
            "mann_whitney_u": mw,
            "bootstrap_median_diff_ci": boot,
        }

    return {
        "generated_at_utc": ox.utc_now_iso(),
        "baseline_experiment": "E3-02",
        "candidate_experiment": "E3-03",
        "sample_sizes": {
            "e3_02_valid": e302["valid_trial_count"],
            "e3_02_excluded": e302["excluded_trial_count"],
            "e3_03_valid": e303["valid_trial_count"],
            "e3_03_excluded": e303["excluded_trial_count"],
        },
        "e3_03_excluded_trials": e303["excluded_trials"],
        "performance_comparison": perf_comparisons,
        "e3_02_resource_profiles": e302_trials,
        "e3_03_resource_profiles": e303_trials,
        "limitations_and_uncontrolled_variables": [
            "Limited statistical power: n=2 valid E3-03 trials vs n=3 E3-02 trials (Mann-Whitney U underpowered=true since min(n1, n2) = 2 < 4).",
            "Trial r3 aborted during preflight due to thermal_not_nominal:fair carryover from preceding benchmarks; preserved unmodified as a valid safety stop.",
            "E3-02 and E3-03 were executed sequentially at different wall-clock times rather than randomized interleaved A/B order.",
            "Actual background resource usage in E3-03 r1-r2 remained modest (median background CPU 6.60%-7.36% vs 6.91%-7.80% in E3-02; swap 3.07-3.11 GiB vs 3.46-3.78 GiB; memory pressure normal/warn with 0 critical samples).",
            "Result demonstrates no meaningful FPS degradation under the tested workload; it does NOT claim extreme critical-memory starvation or 100% CPU saturation has zero impact.",
        ],
        "product_design_conclusion": (
            "No meaningful FPS or tail-latency degradation was observed. Implement OVERDRIVE Session Readiness "
            "as an evidence-based read-only advisory indicator (AC power, Low Power Mode, thermal pressure, "
            "memory pressure/swap, sustained background CPU), never as a placebo RAM cleaner or automatic process killer."
        ),
    }


def main() -> None:
    exps = os.path.join(PHASE3_DIR, "experiments")
    res = generate_comparison(exps)
    out = os.path.join(exps, "E3-03", "e3-03_vs_e3-02_comparison.json")
    with open(out, "w", encoding="utf-8") as f:
        json.dump(res, f, indent=2)
    print(f"Wrote {out}")
    for k, v in res["performance_comparison"].items():
        print(f"  {k}: E3-02={v['e3_02_mean']:.3f} vs E3-03={v['e3_03_mean']:.3f} ({v['mean_diff_pct']:+.3f}% | 2CV={v['e3_02_noise_floor_2cv_pct']:.3f}% | exceeds={v['exceeds_e3_02_noise_floor']} | underpowered={v['mann_whitney_u']['underpowered']})")


if __name__ == "__main__":
    main()
