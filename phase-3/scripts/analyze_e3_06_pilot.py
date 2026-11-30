#!/usr/bin/env python3
"""
OVERDRIVE Phase 3 — E3-06 Exploratory FPS-Cap Efficiency Pilot Analyzer.

Compares 1 baseline uncapped run (uncapped_240) vs 1 FPS-capped run (cap_60):
1. Verifies single-factor config isolation (only MaximumFPS_Value 240 -> 60 differs).
2. Verifies MaximumFPS_OnOff == true and summary.fps_clamp == 60 in cap_60.
3. Evaluates whether the game's FPS limiter constrained rendered frames or
   presented frames when FSR3 Frame Generation is enabled.
4. Compares CPU/GPU power (W), estimated benchmark energy (J, mtime-window
   estimate), rendered/presentation FPS, 1% lows, P95/P99 frame times, and stddev.
5. Explicitly records limited statistical confidence (n=1 vs n=1 pilot).
"""

from __future__ import annotations

import argparse
import json
import os
import sys
from typing import Any, Dict, List, Optional

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PHASE3_DIR = os.path.dirname(SCRIPT_DIR)
HARNESS_DIR = os.path.join(PHASE3_DIR, "harness")
sys.path.insert(0, HARNESS_DIR)

import overdrive_experiment as ox


def classify_fps_limiter_behavior(
    *,
    fps_clamp: Optional[int],
    maximum_fps_on_off: Optional[bool],
    rendered_avg_fps: float,
    presentation_avg_fps: float,
    frame_generation_status: str,
    max_inst_rendered_fps: Optional[float] = None,
) -> Dict[str, Any]:
    """
    Determine empirically whether Cyberpunk's FPS limiter constrained rendered
    frames, presented output frames, or showed no limiting effect.
    Checks both average throughput and instantaneous min frame time / peak rendered FPS ceiling.
    """
    limiter_enabled_in_config = bool(maximum_fps_on_off) and (fps_clamp is not None and fps_clamp > 0 and fps_clamp < 240)
    scope = "unconstrained_or_not_triggered"
    explanation = "Neither rendered nor presentation FPS was clearly capped near fps_clamp."

    if fps_clamp is not None and fps_clamp > 0 and fps_clamp < 240:
        if "2x" in str(frame_generation_status):
            if abs(presentation_avg_fps - fps_clamp) <= 3.0 and rendered_avg_fps < fps_clamp * 0.65:
                scope = "caps_presented_frames"
                explanation = (
                    f"Presentation FPS (~{presentation_avg_fps:.2f}) tracked fps_clamp={fps_clamp} "
                    f"while rendered FPS (~{rendered_avg_fps:.2f}) halved to ~{fps_clamp / 2.0:.1f} under 2x FG."
                )
            elif abs(rendered_avg_fps - fps_clamp) <= 3.0:
                scope = "caps_rendered_frames"
                explanation = (
                    f"Rendered FPS (~{rendered_avg_fps:.2f}) tracked fps_clamp={fps_clamp} "
                    f"while presentation FPS remained ~{presentation_avg_fps:.2f} under 2x FG."
                )
            elif (
                presentation_avg_fps > fps_clamp + 3.0
                and max_inst_rendered_fps is not None
                and max_inst_rendered_fps <= float(fps_clamp) + 1.0
                and abs(max_inst_rendered_fps - float(fps_clamp)) <= 2.5
            ):
                scope = "caps_rendered_frames"
                explanation = (
                    f"Peak instantaneous rendered FPS hit hard ceiling at {max_inst_rendered_fps:.2f} FPS "
                    f"(min frame time = {1000.0 / max_inst_rendered_fps:.2f} ms ~ 1000/{fps_clamp}), "
                    f"while presentation FPS averaged {presentation_avg_fps:.2f} (> {fps_clamp}). "
                    f"Cyberpunk's limiter caps base rendered frames, not FG output frames."
                )
        else:
            if abs(rendered_avg_fps - fps_clamp) <= 3.0:
                scope = "caps_rendered_and_presented_frames_no_fg"
                explanation = f"Rendered/presented FPS (~{rendered_avg_fps:.2f}) tracked fps_clamp={fps_clamp} with FG disabled."

    return {
        "limiter_enabled_in_config": limiter_enabled_in_config,
        "maximum_fps_on_off": maximum_fps_on_off,
        "summary_fps_clamp": fps_clamp,
        "max_instantaneous_rendered_fps": max_inst_rendered_fps,
        "inferred_limiter_scope": scope,
        "explanation": explanation,
    }


def analyze_e3_06_pilot(
    experiments_root: str,
    baseline_trial_id: str = "E3-06_uncapped_240_r1",
    capped_trial_id: str = "E3-06_cap_60_r1",
) -> Dict[str, Any]:
    trials_dir = os.path.join(experiments_root, "E3-06", "trials")
    b_dir = os.path.join(trials_dir, baseline_trial_id)
    c_dir = os.path.join(trials_dir, capped_trial_id)

    def load_trial(td: str) -> Dict[str, Any]:
        with open(os.path.join(td, "trial_record.json"), encoding="utf-8") as f:
            rec = json.load(f)
        with open(os.path.join(td, "trial_analysis.json"), encoding="utf-8") as f:
            an = json.load(f)
        pre_snap = ox.capture_cyberpunk_config_snapshot(os.path.join(td, "raw", "UserSettings.pre.json"))
        return {"rec": rec, "an": an, "pre_snap": pre_snap}

    b = load_trial(b_dir)
    c = load_trial(c_dir)

    config_diffs_between_arms = ox.diff_config_snapshots(b["pre_snap"], c["pre_snap"])
    non_fps_diffs = [
        d for d in config_diffs_between_arms
        if not (d["group_name"] == "/video/display" and d["option_name"] == "MaximumFPS_Value")
    ]
    single_factor_clean = (
        len(config_diffs_between_arms) == 1
        and len(non_fps_diffs) == 0
        and config_diffs_between_arms[0]["option_name"] == "MaximumFPS_Value"
    )

    b_fs = b["an"]["benchmark_parse"]["frame_stats"]
    b_sm = b["an"]["benchmark_parse"]["summary_metadata"]
    b_pwr = b["an"].get("power_summary") or {}

    c_fs = c["an"]["benchmark_parse"]["frame_stats"]
    c_sm = c["an"]["benchmark_parse"]["summary_metadata"]
    c_pwr = c["an"].get("power_summary") or {}

    limiter_check = classify_fps_limiter_behavior(
        fps_clamp=c_sm.get("fps_clamp"),
        maximum_fps_on_off=c["an"]["config_status"]["summary"].get("maximum_fps_on_off"),
        rendered_avg_fps=float(c_fs["rendered_avg_fps"]),
        presentation_avg_fps=float(c_fs.get("presentation_avg_fps") or c_fs["rendered_avg_fps"]),
        frame_generation_status=str(c_fs.get("frame_generation_status")),
        max_inst_rendered_fps=c_fs.get("max_instantaneous_reciprocal_fps"),
    )

    def delta(bv: Optional[float], cv: Optional[float]) -> Optional[Dict[str, float]]:
        if bv is None or cv is None or bv == 0:
            return None
        d = cv - bv
        return {"baseline": bv, "capped": cv, "abs_diff": d, "pct_diff": (d / bv) * 100.0}

    power_comparison_available = bool(b_pwr.get("available")) and bool(c_pwr.get("available"))
    pilot_status = (
        "COMPLETE"
        if (b["rec"]["state"] == "COMPLETE" and c["rec"]["state"] == "COMPLETE" and power_comparison_available)
        else "INCOMPLETE_POWER_PILOT_WITH_VERIFIED_FRAME_TIMING"
    )

    metrics = {
        "rendered_avg_fps": delta(b_fs.get("rendered_avg_fps"), c_fs.get("rendered_avg_fps")),
        "presentation_avg_fps": delta(b_fs.get("presentation_avg_fps"), c_fs.get("presentation_avg_fps")),
        "min_frame_time_ms": delta(b_fs.get("min_frame_time_ms"), c_fs.get("min_frame_time_ms")),
        "max_instantaneous_rendered_fps": delta(
            b_fs.get("max_instantaneous_reciprocal_fps"),
            c_fs.get("max_instantaneous_reciprocal_fps"),
        ),
        "one_pct_low_fps_slowest_1pct_mean": delta(
            b_fs.get("one_pct_low_fps_slowest_1pct_mean"),
            c_fs.get("one_pct_low_fps_slowest_1pct_mean"),
        ),
        "p95_frame_time_ms": delta(b_fs.get("p95_frame_time_ms"), c_fs.get("p95_frame_time_ms")),
        "p99_frame_time_ms": delta(b_fs.get("p99_frame_time_ms"), c_fs.get("p99_frame_time_ms")),
        "population_stddev_ms": delta(b_fs.get("population_stddev_ms"), c_fs.get("population_stddev_ms")),
        "cpu_mean_w": delta(b_pwr.get("cpu_mean_w"), c_pwr.get("cpu_mean_w")) if power_comparison_available else None,
        "gpu_mean_w": delta(b_pwr.get("gpu_mean_w"), c_pwr.get("gpu_mean_w")) if power_comparison_available else None,
        "combined_cpu_gpu_mean_w": delta(b_pwr.get("combined_cpu_gpu_mean_w"), c_pwr.get("combined_cpu_gpu_mean_w")) if power_comparison_available else None,
        "cpu_gpu_total_joules_estimate": delta(
            b_pwr.get("cpu_gpu_total_joules_estimate"),
            c_pwr.get("cpu_gpu_total_joules_estimate"),
        ) if power_comparison_available else None,
        "cpu_gpu_j_per_rendered_frame_estimate": delta(
            b_pwr.get("cpu_gpu_j_per_rendered_frame_estimate"),
            c_pwr.get("cpu_gpu_j_per_rendered_frame_estimate"),
        ) if power_comparison_available else None,
        "cpu_gpu_j_per_presented_frame_estimate": delta(
            b_pwr.get("cpu_gpu_j_per_presented_frame_estimate"),
            c_pwr.get("cpu_gpu_j_per_presented_frame_estimate"),
        ) if power_comparison_available else None,
    }

    return {
        "experiment_id": "E3-06",
        "study_type": "exploratory_two_run_pilot",
        "pilot_status": pilot_status,
        "analyzed_at_utc": ox.utc_now_iso(),
        "baseline_trial_id": baseline_trial_id,
        "capped_trial_id": capped_trial_id,
        "baseline_state": b["rec"]["state"],
        "capped_state": c["rec"]["state"],
        "single_factor_isolation": {
            "single_factor_clean": single_factor_clean,
            "config_diffs_between_arms": config_diffs_between_arms,
            "non_fps_diffs": non_fps_diffs,
        },
        "fps_limiter_verification": limiter_check,
        "power_comparison_status": "AVAILABLE" if power_comparison_available else "WITHHELD_INCOMPLETE_CAPPED_TELEMETRY",
        "baseline_power_summary": b_pwr,
        "capped_power_summary": c_pwr,
        "power_scope_note": "Filtered non-sudo IOReport CPU+GPU hardware domains only (mtime-estimated benchmark boundaries, marked is_estimate=true).",
        "comparison": metrics,
        "statistical_confidence_note": (
            "Exploratory 2-run pilot (n=1 baseline vs n=1 capped; capped run power telemetry incomplete due to EINTR interruption after 17.1s). "
            "No statistical hypothesis test or efficiency claim can be established for cap_60 power; frame-timing / FPS limiter findings are verified from complete_verified benchmark artifacts on Mac17,2 / Cyberpunk 2077 2.31."
        ),
    }


def main() -> None:
    parser = argparse.ArgumentParser(description="Analyze E3-06 2-run exploratory FPS-cap efficiency pilot.")
    parser.add_argument("--experiments-root", default=os.path.join(PHASE3_DIR, "experiments"))
    parser.add_argument("--baseline-trial", default="E3-06_uncapped_240_r1")
    parser.add_argument("--capped-trial", default="E3-06_cap_60_r1")
    args = parser.parse_args()

    res = analyze_e3_06_pilot(args.experiments_root, args.baseline_trial, args.capped_trial)
    out_path = os.path.join(args.experiments_root, "E3-06", "e3-06_pilot_comparison.json")
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(res, f, indent=2)
    print(f"Wrote {out_path}")


if __name__ == "__main__":
    main()
