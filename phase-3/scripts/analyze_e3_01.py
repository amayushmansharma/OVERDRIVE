#!/usr/bin/env python3
"""
OVERDRIVE Phase 3 — Experiment E3-01 Analyzer (Hardened for E3-01_r2).

Implements all E3-01 remediation requirements:
1. Active workload gating: requires (a) complete_verified benchmark artifact,
   (b) sustained active GPU workload coverage across the benchmark window
   (never passes on 1 active sample or on GPU>5W without a benchmark), and
   (c) temporal attribution of benchmark artifacts inside the observation window.
2. Equal-coverage energy validation: detects missing gaps, duplicated intervals,
   same-stream overlaps, negative/counter-reset/invalid values; integrates CPU
   and GPU energy strictly over shared valid interval intersections, reporting
   per-domain valid coverage % and separating whole-session vs benchmark-window agreement.
3. Timestamp validation: floor-inequality intersection [L, U] for powermetrics plist
   <date> truncation, invalid intersection rejection, lower/upper bound sensitivity
   analysis, and OVERDRIVE wall-clock vs monotonic/sampling-latency validation.
4. Direct interval integration only (power_w * actual_dt_s); never trapezoidal.
"""

from __future__ import annotations

import argparse
import json
import math
import os
import plistlib
import subprocess
import sys
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional, Sequence, Tuple

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PHASE3_DIR = os.path.dirname(SCRIPT_DIR)
REPO_ROOT = os.path.dirname(PHASE3_DIR)
HARNESS_DIR = os.path.join(PHASE3_DIR, "harness")
sys.path.insert(0, HARNESS_DIR)

import overdrive_experiment as ox


def parse_iso_utc(ts_str: str) -> float:
    if ts_str.endswith("Z"):
        ts_str = ts_str[:-1] + "+00:00"
    dt = datetime.fromisoformat(ts_str)
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    return dt.timestamp()


def _intersect_interval_sets(
    set_a: Sequence[Tuple[float, float]],
    set_b: Sequence[Tuple[float, float]],
) -> List[Tuple[float, float]]:
    out: List[Tuple[float, float]] = []
    for a0, a1 in set_a:
        if a1 <= a0:
            continue
        for b0, b1 in set_b:
            if b1 <= b0:
                continue
            s0, s1 = max(a0, b0), min(a1, b1)
            if s1 > s0 + 1e-12:
                out.append((s0, s1))
    out.sort()
    # Merge adjacent/touching segments cleanly
    merged: List[Tuple[float, float]] = []
    for s0, s1 in out:
        if merged and s0 <= merged[-1][1] + 1e-12:
            merged[-1] = (merged[-1][0], max(merged[-1][1], s1))
        else:
            merged.append((s0, s1))
    return merged


def _merge_disjoint_valid_intervals(
    intervals: Sequence[Tuple[float, float]],
    overlap_tolerance_s: float = 0.010,
) -> Tuple[List[Tuple[float, float]], int, int, int]:
    """
    Validate sorted intervals for duplicates and same-stream overlaps.
    Sub-10ms overlaps caused by wall_time_utc 1ms rounding + SamplingCoordinator call latency
    are tracked separately as minor_jitter_count and clipped seamlessly without double-counting;
    overlaps > overlap_tolerance_s are flagged as corrupted self_overlap_count.
    Returns (clean_disjoint_intervals, duplicate_count, self_overlap_count, minor_jitter_count).
    """
    sorted_iv = sorted(intervals)
    clean: List[Tuple[float, float]] = []
    dup_count = 0
    overlap_count = 0
    minor_jitter_count = 0
    for s0, s1 in sorted_iv:
        if s1 <= s0:
            continue
        if not clean:
            clean.append((s0, s1))
            continue
        p0, p1 = clean[-1]
        if abs(s0 - p0) <= 1e-6 and abs(s1 - p1) <= 1e-6:
            dup_count += 1
        elif s0 < p1 - overlap_tolerance_s:
            overlap_count += 1
            if s1 > p1:
                clean.append((p1, s1))
        elif s0 < p1:
            minor_jitter_count += 1
            if s1 > p1:
                clean.append((p1, s1))
        else:
            clean.append((s0, s1))
    return clean, dup_count, overlap_count, minor_jitter_count


def load_powermetrics_plist_stream(
    path: str,
    anchor_override_s: Optional[float] = None,
) -> Tuple[List[Dict[str, Any]], Dict[str, Any]]:
    with open(path, "rb") as f:
        raw = f.read()
    chunks = [c for c in raw.split(b"\x00") if c.strip()]
    intervals: List[Dict[str, Any]] = []
    gap_count = 0
    invalid_elapsed_count = 0

    for idx, chunk in enumerate(chunks):
        doc = plistlib.loads(chunk)
        ts_val = doc.get("timestamp")
        if not isinstance(ts_val, datetime):
            raise ValueError(f"powermetrics plist chunk {idx} missing datetime 'timestamp'")
        if ts_val.tzinfo is None:
            ts_val = ts_val.replace(tzinfo=timezone.utc)
        t_end = ts_val.timestamp()

        elapsed_ns = doc.get("elapsed_ns")
        if elapsed_ns is None or float(elapsed_ns) <= 0:
            invalid_elapsed_count += 1
            continue
        dt_s = float(elapsed_ns) / 1e9

        proc = doc.get("processor") or {}
        gpu = doc.get("gpu") or {}

        cpu_mw = proc.get("cpu_power")
        gpu_mw = proc.get("gpu_power")
        if gpu_mw is None:
            gpu_mw = gpu.get("gpu_power")
        ane_mw = proc.get("ane_power")
        comb_mw = proc.get("combined_power")

        cpu_mj_direct = proc.get("cpu_energy")
        gpu_mj_direct = proc.get("gpu_energy") if proc.get("gpu_energy") is not None else gpu.get("gpu_energy")

        cpu_w = float(cpu_mw) / 1000.0 if cpu_mw is not None else None
        gpu_w = float(gpu_mw) / 1000.0 if gpu_mw is not None else None
        ane_w = float(ane_mw) / 1000.0 if ane_mw is not None else None
        comb_w = float(comb_mw) / 1000.0 if comb_mw is not None else None

        cpu_valid = cpu_w is not None and math.isfinite(cpu_w) and cpu_w >= 0.0
        gpu_valid = gpu_w is not None and math.isfinite(gpu_w) and gpu_w >= 0.0

        cpu_j = (cpu_w * dt_s) if cpu_valid else None
        gpu_j = (gpu_w * dt_s) if gpu_valid else None

        intervals.append({
            "index": idx,
            "raw_t_end": t_end,
            "dt_s": dt_s,
            "cpu_w": cpu_w if cpu_valid else None,
            "gpu_w": gpu_w if gpu_valid else None,
            "ane_w": ane_w,
            "combined_w": comb_w,
            "cpu_j": cpu_j,
            "gpu_j": gpu_j,
            "cpu_valid": cpu_valid,
            "gpu_valid": gpu_valid,
            "proc_cpu_energy_mj": cpu_mj_direct,
            "proc_gpu_energy_mj": proc.get("gpu_energy"),
            "gpu_gpu_energy_mj": gpu.get("gpu_energy"),
            "gpu_freq_hz": gpu.get("freq_hz"),
            "gpu_idle_ratio": gpu.get("idle_ratio"),
            "thermal_pressure": doc.get("thermal_pressure"),
        })

    cum = 0.0
    lows: List[float] = []
    highs: List[float] = []
    mean_terms: List[float] = []
    for item in intervals:
        cum += item["dt_s"]
        item["_cum_end"] = cum
        rt = item["raw_t_end"]
        lows.append(rt - cum)
        highs.append(rt + 1.0 - cum)
        mean_terms.append(rt - cum + 0.5)

    L = max(lows) if lows else 0.0
    U = min(highs) if highs else 0.0
    floor_consistent = bool(intervals) and (L <= U)

    if anchor_override_s is not None:
        t_anchor = anchor_override_s
        anchor_method = "explicit_bound_override"
    elif floor_consistent:
        t_anchor = 0.5 * (L + U)
        anchor_method = "floor_interval_intersection"
    else:
        t_anchor = (sum(mean_terms) / len(mean_terms)) if mean_terms else 0.0
        anchor_method = "invalid_floor_intersection_fallback"

    floor_mismatches = 0
    prev_end = t_anchor
    for item in intervals:
        t_end_cont = t_anchor + item.pop("_cum_end")
        if math.floor(t_end_cont) != int(round(item["raw_t_end"])):
            floor_mismatches += 1
        item["t_start"] = prev_end
        item["t_end"] = t_end_cont
        prev_end = t_end_cont

    # Flag any large time jumps or duplicate raw timestamps combined with unexpected jumps
    if len(intervals) > 1:
        for i in range(1, len(intervals)):
            # Check gap relative to raw_t_end steps vs elapsed_ns
            raw_jump = intervals[i]["raw_t_end"] - intervals[i - 1]["raw_t_end"]
            if raw_jump > max(2.0, intervals[i]["dt_s"] + 1.5):
                gap_count += 1

    anchor_meta = {
        "anchor_method": anchor_method,
        "anchor_start_utc": datetime.fromtimestamp(t_anchor, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ"),
        "anchor_lower_utc": datetime.fromtimestamp(L, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ"),
        "anchor_upper_utc": datetime.fromtimestamp(U, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ"),
        "anchor_lower_s": L,
        "anchor_upper_s": U,
        "anchor_midpoint_s": 0.5 * (L + U) if floor_consistent else None,
        "floor_constraint_satisfied": floor_consistent,
        "floor_constraint_width_ms": ((U - L) * 1000.0) if floor_consistent else ((U - L) * 1000.0),
        "floor_mismatches": floor_mismatches,
        "sample_count": len(intervals),
        "invalid_elapsed_count": invalid_elapsed_count,
        "raw_timestamp_gap_count": gap_count,
    }
    return intervals, anchor_meta


def load_overdrive_jsonl_stream(path: str) -> Tuple[List[Dict[str, Any]], Dict[str, Any]]:
    intervals: List[Dict[str, Any]] = []
    seen_indices: set[int] = set()
    duplicate_indices = 0
    missing_index_gaps = 0
    non_monotonic_wall = 0
    invalid_cpu_count = 0
    invalid_gpu_count = 0
    sampling_durations_ms: List[float] = []
    wall_vs_mono_diffs_ms: List[float] = []

    prev_idx: Optional[int] = None
    prev_wall: Optional[float] = None
    prev_mono_ns: Optional[int] = None

    with open(path, "r", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            doc = json.loads(line)
            idx = int(doc["sample_index"])
            if idx in seen_indices:
                duplicate_indices += 1
            seen_indices.add(idx)
            if prev_idx is not None and idx > prev_idx + 1:
                missing_index_gaps += (idx - prev_idx - 1)
            prev_idx = idx

            t_end = parse_iso_utc(doc["wall_time_utc"])
            if prev_wall is not None and t_end <= prev_wall:
                non_monotonic_wall += 1

            mono_ns = doc.get("monotonic_timestamp_ns")
            if prev_wall is not None and prev_mono_ns is not None and mono_ns is not None:
                dw_ms = (t_end - prev_wall) * 1000.0
                dm_ms = (int(mono_ns) - prev_mono_ns) / 1e6
                wall_vs_mono_diffs_ms.append(abs(dw_ms - dm_ms))
            prev_wall = t_end
            prev_mono_ns = int(mono_ns) if mono_ns is not None else None

            if doc.get("sampling_duration_ms") is not None:
                sampling_durations_ms.append(float(doc["sampling_duration_ms"]))

            dt_fallback = doc.get("elapsed_interval_s")
            cpu_w, cpu_dt, cpu_avail = None, None, None
            gpu_w, gpu_dt, gpu_avail = None, None, None
            thermal_state = None

            for m in doc.get("metrics", []):
                name = m.get("metric")
                val = m.get("value")
                iv = m.get("interval_s")
                av = m.get("availability")
                if name == "power.cpu.experimental":
                    cpu_avail = av
                    if val is not None and iv is not None and math.isfinite(float(val)) and float(val) >= 0.0 and float(iv) > 0.0 and av in ("available", "experimental"):
                        cpu_w, cpu_dt = float(val), float(iv)
                    else:
                        invalid_cpu_count += 1
                elif name == "power.gpu.experimental":
                    gpu_avail = av
                    if val is not None and iv is not None and math.isfinite(float(val)) and float(val) >= 0.0 and float(iv) > 0.0 and av in ("available", "experimental"):
                        gpu_w, gpu_dt = float(val), float(iv)
                    else:
                        invalid_gpu_count += 1
                elif name == "thermal.state" and val is not None:
                    thermal_state = val

            dt_s = cpu_dt or gpu_dt or (float(dt_fallback) if dt_fallback is not None else None)
            if dt_s is None or dt_s <= 0:
                continue

            intervals.append({
                "sample_index": idx,
                "t_start": t_end - dt_s,
                "t_end": t_end,
                "dt_s": dt_s,
                "cpu_w": cpu_w,
                "gpu_w": gpu_w,
                "cpu_j": (cpu_w * dt_s) if cpu_w is not None else None,
                "gpu_j": (gpu_w * dt_s) if gpu_w is not None else None,
                "cpu_valid": cpu_w is not None and (cpu_dt == dt_s or cpu_dt is not None),
                "gpu_valid": gpu_w is not None and (gpu_dt == dt_s or gpu_dt is not None),
                "cpu_dt_s": cpu_dt,
                "gpu_dt_s": gpu_dt,
                "cpu_availability": cpu_avail,
                "gpu_availability": gpu_avail,
                "thermal_state": thermal_state,
                "missed_deadline": bool(doc.get("missed_deadline", False)),
                "sampling_duration_ms": doc.get("sampling_duration_ms"),
                "target_process": doc.get("target_process"),
            })

    # Detect self-overlaps and gaps within OVERDRIVE continuous interval sequence
    _, od_dup_iv, od_self_overlap, od_minor_jitter = _merge_disjoint_valid_intervals([(x["t_start"], x["t_end"]) for x in intervals])
    od_time_gaps = 0
    sorted_od = sorted(intervals, key=lambda x: x["t_start"])
    for i in range(1, len(sorted_od)):
        if sorted_od[i]["t_start"] - sorted_od[i - 1]["t_end"] > 0.25:
            od_time_gaps += 1

    stream_meta = {
        "sample_count": len(intervals),
        "duplicate_sample_indices": duplicate_indices,
        "missing_index_gaps": missing_index_gaps,
        "non_monotonic_wall_timestamps": non_monotonic_wall,
        "duplicate_intervals": od_dup_iv,
        "self_overlapping_intervals": od_self_overlap,
        "minor_boundary_jitter_intervals_lt_10ms": od_minor_jitter,
        "time_gaps_gt_250ms": od_time_gaps,
        "invalid_cpu_samples": invalid_cpu_count,
        "invalid_gpu_samples": invalid_gpu_count,
        "max_wall_vs_mono_drift_ms": max(wall_vs_mono_diffs_ms) if wall_vs_mono_diffs_ms else None,
        "mean_sampling_duration_ms": (sum(sampling_durations_ms) / len(sampling_durations_ms)) if sampling_durations_ms else None,
        "max_sampling_duration_ms": max(sampling_durations_ms) if sampling_durations_ms else None,
    }
    return intervals, stream_meta


def interval_overlap(a0: float, a1: float, b0: float, b1: float) -> float:
    return max(0.0, min(a1, b1) - max(a0, b0))


def analyze_cross_validation(
    pm_intervals: Sequence[Dict[str, Any]],
    od_intervals: Sequence[Dict[str, Any]],
    pm_meta: Optional[Dict[str, Any]] = None,
    od_meta: Optional[Dict[str, Any]] = None,
    benchmark_context: Optional[Dict[str, Any]] = None,
    active_gpu_threshold_w: float = 5.0,
    min_active_windows_for_verdict: int = 10,
    min_active_coverage_fraction: float = 0.50,
    min_benchmark_duration_s: float = 20.0,
    min_shared_valid_coverage_fraction: float = 0.90,
) -> Dict[str, Any]:
    if not pm_intervals or not od_intervals:
        raise ValueError("Both powermetrics and OVERDRIVE interval streams must be non-empty")

    pm_meta = pm_meta or {"floor_constraint_satisfied": True}
    od_meta = od_meta or {}
    benchmark_context = benchmark_context or {}

    pm_start, pm_end = min(x["t_start"] for x in pm_intervals), max(x["t_end"] for x in pm_intervals)
    od_start, od_end = min(x["t_start"] for x in od_intervals), max(x["t_end"] for x in od_intervals)

    overlap_start = max(pm_start, od_start)
    overlap_end = min(pm_end, od_end)
    if overlap_end <= overlap_start:
        raise ValueError(
            f"Zero wall-clock timestamp overlap between powermetrics [{pm_start:.3f}, {pm_end:.3f}] "
            f"and OVERDRIVE [{od_start:.3f}, {od_end:.3f}]"
        )
    overlap_duration_s = overlap_end - overlap_start

    # Check stream integrity violations per stream
    _, pm_dup_iv, pm_self_ov, _ = _merge_disjoint_valid_intervals([(x["t_start"], x["t_end"]) for x in pm_intervals])
    _, od_dup_iv, od_self_ov, _ = _merge_disjoint_valid_intervals([(x["t_start"], x["t_end"]) for x in od_intervals])
    od_dup_total = od_dup_iv + int(od_meta.get("duplicate_sample_indices", 0))
    od_gap_total = int(od_meta.get("missing_index_gaps", 0)) + int(od_meta.get("time_gaps_gt_250ms", 0))
    pm_gap_total = int(pm_meta.get("raw_timestamp_gap_count", 0)) + int(pm_meta.get("invalid_elapsed_count", 0))

    # Determine optional benchmark sub-window [bench_start, bench_end] inside overlap
    bench_verified = bool(benchmark_context.get("complete_verified", False))
    bench_duration_s = benchmark_context.get("benchmark_duration_s")
    bench_attr_valid = bool(benchmark_context.get("temporal_attribution_valid", False))
    bench_window_tuple = benchmark_context.get("benchmark_window_utc")
    if bench_window_tuple is not None:
        bw0, bw1 = float(bench_window_tuple[0]), float(bench_window_tuple[1])
        bench_span_clipped = [(max(bw0, overlap_start), min(bw1, overlap_end))] if min(bw1, overlap_end) > max(bw0, overlap_start) else []
    else:
        bench_span_clipped = []

    def evaluate_domain(domain: str) -> Dict[str, Any]:
        valid_key = f"{domain}_valid"
        j_key = f"{domain}_j"
        w_key = f"{domain}_w"

        pm_raw_valid = [(max(x["t_start"], overlap_start), min(x["t_end"], overlap_end)) for x in pm_intervals if x.get(valid_key, True) and min(x["t_end"], overlap_end) > max(x["t_start"], overlap_start)]
        od_raw_valid = [(max(x["t_start"], overlap_start), min(x["t_end"], overlap_end)) for x in od_intervals if x.get(valid_key, True) and min(x["t_end"], overlap_end) > max(x["t_start"], overlap_start)]

        pm_disjoint, _, _, _ = _merge_disjoint_valid_intervals(pm_raw_valid)
        od_disjoint, _, _, _ = _merge_disjoint_valid_intervals(od_raw_valid)
        shared_segments = _intersect_interval_sets(pm_disjoint, od_disjoint)

        pm_valid_s = sum(b - a for a, b in pm_disjoint)
        od_valid_s = sum(b - a for a, b in od_disjoint)
        shared_valid_s = sum(b - a for a, b in shared_segments)

        pm_valid_pct = (pm_valid_s / overlap_duration_s) * 100.0 if overlap_duration_s > 0 else 0.0
        od_valid_pct = (od_valid_s / overlap_duration_s) * 100.0 if overlap_duration_s > 0 else 0.0
        shared_valid_pct = (shared_valid_s / overlap_duration_s) * 100.0 if overlap_duration_s > 0 else 0.0

        def integrate_over_segments(intervals: Sequence[Dict[str, Any]], segs: Sequence[Tuple[float, float]]) -> Tuple[float, float]:
            tot_j, cov_s = 0.0, 0.0
            for item in intervals:
                if not item.get(valid_key, True):
                    continue
                j = item.get(j_key)
                dt = item["dt_s"]
                if j is None or dt <= 0:
                    continue
                for s0, s1 in segs:
                    ov = interval_overlap(item["t_start"], item["t_end"], s0, s1)
                    if ov > 0:
                        tot_j += float(j) * (ov / dt)
                        cov_s += ov
            return tot_j, cov_s

        pm_session_j, pm_session_cov = integrate_over_segments(pm_intervals, shared_segments)
        od_session_j, od_session_cov = integrate_over_segments(od_intervals, shared_segments)
        session_j_diff_pct = ((od_session_j - pm_session_j) / pm_session_j * 100.0) if pm_session_j > 0 else None

        # Matched powermetrics windows clipped strictly to shared valid segments!
        matched_windows: List[Dict[str, Any]] = []
        for pm in pm_intervals:
            if not pm.get(valid_key, True):
                continue
            win_segs = _intersect_interval_sets([(pm["t_start"], pm["t_end"])], shared_segments)
            win_ov_s = sum(b - a for a, b in win_segs)
            if win_ov_s < 0.75 * pm["dt_s"]:
                continue  # Exclude partially-covered edge or gap-corrupted windows

            od_j_win, od_dt_win = integrate_over_segments(od_intervals, win_segs)
            if od_dt_win < 0.90 * win_ov_s:
                continue

            pm_w_val = float(pm[w_key])
            od_w_val = od_j_win / od_dt_win
            err_w = od_w_val - pm_w_val
            rel_pct = (err_w / pm_w_val * 100.0) if pm_w_val > 0.05 else None

            win_mid = 0.5 * (win_segs[0][0] + win_segs[-1][1])
            in_bench_window = (
                bool(bench_span_clipped)
                and win_segs[0][0] >= bench_span_clipped[0][0] - 0.1
                and win_segs[-1][1] <= bench_span_clipped[0][1] + 0.1
            )
            is_gpu_above_thresh = (pm.get("gpu_w") is not None and float(pm["gpu_w"]) >= active_gpu_threshold_w)

            matched_windows.append({
                "pm_index": pm["index"],
                "window_start_utc": datetime.fromtimestamp(win_segs[0][0], timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ"),
                "window_end_utc": datetime.fromtimestamp(win_segs[-1][1], timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ"),
                "overlap_s": win_ov_s,
                "in_benchmark_window": in_bench_window,
                "gpu_above_threshold": is_gpu_above_thresh,
                "pm_w": pm_w_val,
                "od_w": od_w_val,
                "err_w": err_w,
                "rel_err_pct": rel_pct,
            })

        def error_summary(subset: Sequence[Dict[str, Any]], segs_for_j: Sequence[Tuple[float, float]]) -> Optional[Dict[str, Any]]:
            if not subset:
                return None
            pm_ws = [float(w["pm_w"]) for w in subset]
            od_ws = [float(w["od_w"]) for w in subset]
            errs = [float(w["err_w"]) for w in subset]
            abs_errs = [abs(e) for e in errs]
            rels = [float(w["rel_err_pct"]) for w in subset if w.get("rel_err_pct") is not None]
            abs_rels = [abs(r) for r in rels]
            pm_j_sub, cov_sub = integrate_over_segments(pm_intervals, segs_for_j)
            od_j_sub, _ = integrate_over_segments(od_intervals, segs_for_j)
            j_diff = ((od_j_sub - pm_j_sub) / pm_j_sub * 100.0) if pm_j_sub > 0 else None
            abs_sorted = sorted(abs_rels) if abs_rels else []
            return {
                "window_count": len(subset),
                "covered_s": cov_sub,
                "pm_joules": pm_j_sub,
                "od_joules": od_j_sub,
                "integrated_energy_discrepancy_pct": j_diff,
                "pm_stats_w": ox.summary_stats(pm_ws),
                "od_stats_w": ox.summary_stats(od_ws),
                "mae_w": sum(abs_errs) / len(abs_errs),
                "rmse_w": math.sqrt(sum(e * e for e in errs) / len(errs)),
                "signed_bias_w": sum(errs) / len(errs),
                "signed_rel_err_stats_pct": ox.summary_stats(rels) if rels else None,
                "abs_rel_err_stats_pct": ox.summary_stats(abs_rels) if abs_rels else None,
                "abs_rel_err_p95_pct": ox._percentile_sorted(abs_sorted, 95.0) if abs_sorted else None,
                "abs_rel_err_max_pct": max(abs_rels) if abs_rels else None,
            }

        session_summary = error_summary(matched_windows, shared_segments)

        # Benchmark-window metrics (strictly inside verified benchmark span if present, else active GPU inside benchmark)
        bench_shared = _intersect_interval_sets(shared_segments, bench_span_clipped) if bench_span_clipped else []
        if bench_span_clipped:
            bench_wins = [w for w in matched_windows if w["in_benchmark_window"]]
            bench_segs_used = bench_shared
        else:
            bench_wins = []
            bench_segs_used = []
        benchmark_window_summary = error_summary(bench_wins, bench_segs_used) if bench_wins else None

        active_bench_wins = [w for w in bench_wins if w["gpu_above_threshold"]] if bench_wins else []
        active_bench_s = sum(w["overlap_s"] for w in active_bench_wins)
        bench_cov_s = sum(b - a for a, b in bench_shared) if bench_shared else 0.0
        active_cov_of_bench = (active_bench_s / bench_cov_s) if bench_cov_s > 0 else 0.0
        bench_cov_fraction = (bench_cov_s / float(bench_duration_s)) if (bench_duration_s and bench_duration_s > 0) else 0.0

        # Strict acceptance gating checks
        gates: Dict[str, Any] = {
            "anchor_valid": bool(pm_meta.get("floor_constraint_satisfied", True)),
            "stream_integrity_ok": (pm_dup_iv == 0 and pm_self_ov == 0 and od_dup_total == 0 and od_self_ov == 0 and pm_gap_total == 0 and od_gap_total == 0),
            "equal_coverage_ok": (shared_valid_pct >= min_shared_valid_coverage_fraction * 100.0) and (abs(pm_valid_pct - od_valid_pct) <= 10.0),
            "benchmark_complete_verified": bench_verified and (bench_duration_s is not None and float(bench_duration_s) >= min_benchmark_duration_s),
            "temporal_attribution_valid": bench_attr_valid and bool(bench_span_clipped),
            "benchmark_coverage_ok": bench_cov_fraction >= 0.85,
            "sustained_active_gpu_ok": (len(active_bench_wins) >= min_active_windows_for_verdict) and (active_cov_of_bench >= min_active_coverage_fraction),
        }

        if not gates["anchor_valid"]:
            verdict = "INVALIDATED_TIMESTAMP_ANCHOR"
        elif not gates["stream_integrity_ok"]:
            verdict = "INVALIDATED_STREAM_INTERVAL_INTEGRITY"
        elif not gates["equal_coverage_ok"]:
            verdict = "INVALIDATED_UNEQUAL_OR_INSUFFICIENT_COVERAGE"
        elif not gates["benchmark_complete_verified"]:
            verdict = "INCONCLUSIVE_NO_BENCHMARK_ARTIFACT"
        elif not gates["temporal_attribution_valid"] or not gates["benchmark_coverage_ok"] or not gates["sustained_active_gpu_ok"]:
            verdict = "INCONCLUSIVE_INSUFFICIENT_ACTIVE_WORKLOAD"
        else:
            assert benchmark_window_summary is not None
            j_disc = abs(float(benchmark_window_summary["integrated_energy_discrepancy_pct"]))
            med_abs = float(benchmark_window_summary["abs_rel_err_stats_pct"]["median"])
            p95_abs = float(benchmark_window_summary["abs_rel_err_p95_pct"])
            if j_disc <= 5.0 and med_abs <= 5.0 and p95_abs <= 10.0:
                verdict = "CROSS_VALIDATED_ON_TESTED_CYBERPUNK_LOAD"
            elif j_disc <= 10.0 and med_abs <= 10.0:
                verdict = "PARTIALLY_AGREES_WITH_BIAS_OR_VARIANCE"
            else:
                verdict = "DIVERGENT_UNVALIDATED_AT_ACTIVE_LOAD"

        return {
            "domain": domain,
            "verdict": verdict,
            "gates": gates,
            "coverage": {
                "overlap_duration_s": overlap_duration_s,
                "pm_valid_s": pm_valid_s,
                "pm_valid_pct": pm_valid_pct,
                "od_valid_s": od_valid_s,
                "od_valid_pct": od_valid_pct,
                "shared_valid_s": shared_valid_s,
                "shared_valid_pct": shared_valid_pct,
                "unequal_coverage_excluded_s": max(pm_valid_s, od_valid_s) - shared_valid_s,
                "benchmark_covered_s": bench_cov_s,
                "benchmark_coverage_fraction": bench_cov_fraction,
                "active_gpu_windows_in_benchmark": len(active_bench_wins),
                "active_gpu_coverage_of_benchmark_fraction": active_cov_of_bench,
            },
            "whole_session_agreement": session_summary,
            "benchmark_window_agreement": benchmark_window_summary,
            "matched_windows": matched_windows,
        }

    cpu_res = evaluate_domain("cpu")
    gpu_res = evaluate_domain("gpu")

    # Combine per-window rows cleanly across CPU & GPU for unified reporting
    cpu_by_idx = {w["pm_index"]: w for w in cpu_res.pop("matched_windows")}
    gpu_by_idx = {w["pm_index"]: w for w in gpu_res.pop("matched_windows")}
    combined_windows: List[Dict[str, Any]] = []
    for pm in pm_intervals:
        idx = pm["index"]
        cw = cpu_by_idx.get(idx)
        gw = gpu_by_idx.get(idx)
        if cw is None and gw is None:
            continue
        base_w = cw or gw
        combined_windows.append({
            "pm_index": idx,
            "window_start_utc": base_w["window_start_utc"],
            "window_end_utc": base_w["window_end_utc"],
            "overlap_s": base_w["overlap_s"],
            "in_benchmark_window": base_w["in_benchmark_window"],
            "pm_cpu_w": cw["pm_w"] if cw else None,
            "od_cpu_w": cw["od_w"] if cw else None,
            "cpu_err_w": cw["err_w"] if cw else None,
            "cpu_rel_err_pct": cw["rel_err_pct"] if cw else None,
            "pm_gpu_w": gw["pm_w"] if gw else None,
            "od_gpu_w": gw["od_w"] if gw else None,
            "gpu_err_w": gw["err_w"] if gw else None,
            "gpu_rel_err_pct": gw["rel_err_pct"] if gw else None,
            "pm_ane_w": pm.get("ane_w"),
            "pm_combined_w": pm.get("combined_w"),
            "gpu_freq_hz": pm.get("gpu_freq_hz"),
            "gpu_idle_ratio": pm.get("gpu_idle_ratio"),
            "thermal_pressure": pm.get("thermal_pressure"),
        })

    thermal_pressures = sorted({str(pm.get("thermal_pressure")) for pm in pm_intervals if pm.get("thermal_pressure") is not None})
    od_thermal_states = sorted({str(od.get("thermal_state")) for od in od_intervals if od.get("thermal_state") is not None})

    return {
        "timestamp_alignment": {
            "pm_start_utc": datetime.fromtimestamp(pm_start, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ"),
            "pm_end_utc": datetime.fromtimestamp(pm_end, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ"),
            "od_start_utc": datetime.fromtimestamp(od_start, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ"),
            "od_end_utc": datetime.fromtimestamp(od_end, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ"),
            "overlap_start_utc": datetime.fromtimestamp(overlap_start, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ"),
            "overlap_end_utc": datetime.fromtimestamp(overlap_end, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ"),
            "overlap_duration_s": overlap_duration_s,
            "start_offset_s": abs(pm_start - od_start),
            "end_offset_s": abs(pm_end - od_end),
            "synchronization_uncertainty_note": (
                "floor_constraint_width_ms measures ONLY the powermetrics XML <date> whole-second truncation "
                "interval uncertainty; total cross-collector synchronization uncertainty also includes "
                "SamplingCoordinator latency (see od_stream.mean_sampling_duration_ms), Mach wake jitter, "
                "and asynchronous hardware counter polling phase."
            ),
        },
        "stream_integrity": {
            "pm_stream": {
                "sample_count": pm_meta.get("sample_count", len(pm_intervals)),
                "duplicate_intervals": pm_dup_iv,
                "self_overlapping_intervals": pm_self_ov,
                "gap_or_invalid_elapsed": pm_gap_total,
            },
            "od_stream": {
                **od_meta,
                "duplicate_intervals_merged_check": od_dup_iv,
                "self_overlapping_intervals": od_self_ov,
            },
        },
        "powermetrics_anchor": pm_meta,
        "cpu_validation": cpu_res,
        "gpu_validation": gpu_res,
        "thermal_pressures_observed": thermal_pressures,
        "overdrive_thermal_states_observed": od_thermal_states,
        "matched_windows": combined_windows,
    }


def compute_anchor_sensitivity(
    pm_plist_path: str,
    od_jsonl_path: str,
    anchor_meta: Dict[str, Any],
    benchmark_context: Optional[Dict[str, Any]],
) -> Optional[Dict[str, Any]]:
    if not anchor_meta.get("floor_constraint_satisfied"):
        return None
    L = anchor_meta["anchor_lower_s"]
    U = anchor_meta["anchor_upper_s"]
    od, od_meta = load_overdrive_jsonl_stream(od_jsonl_path)

    results = {}
    for label, bound_s in [("lower_bound", L), ("upper_bound", U)]:
        pm_b, pm_meta_b = load_powermetrics_plist_stream(pm_plist_path, anchor_override_s=bound_s)
        cv = analyze_cross_validation(pm_b, od, pm_meta=pm_meta_b, od_meta=od_meta, benchmark_context=benchmark_context)
        cpu_ws = cv["cpu_validation"]["whole_session_agreement"]
        gpu_ws = cv["gpu_validation"]["whole_session_agreement"]
        cpu_bw = cv["cpu_validation"]["benchmark_window_agreement"]
        gpu_bw = cv["gpu_validation"]["benchmark_window_agreement"]
        results[label] = {
            "anchor_s": bound_s,
            "cpu_session_j_diff_pct": cpu_ws["integrated_energy_discrepancy_pct"] if cpu_ws else None,
            "cpu_session_med_abs_rel_pct": cpu_ws["abs_rel_err_stats_pct"]["median"] if cpu_ws else None,
            "gpu_session_j_diff_pct": gpu_ws["integrated_energy_discrepancy_pct"] if gpu_ws else None,
            "gpu_session_med_abs_rel_pct": gpu_ws["abs_rel_err_stats_pct"]["median"] if gpu_ws else None,
            "cpu_bench_j_diff_pct": cpu_bw["integrated_energy_discrepancy_pct"] if cpu_bw else None,
            "cpu_bench_med_abs_rel_pct": cpu_bw["abs_rel_err_stats_pct"]["median"] if cpu_bw else None,
            "gpu_bench_j_diff_pct": gpu_bw["integrated_energy_discrepancy_pct"] if gpu_bw else None,
            "gpu_bench_med_abs_rel_pct": gpu_bw["abs_rel_err_stats_pct"]["median"] if gpu_bw else None,
        }
    return results


def main() -> None:
    parser = argparse.ArgumentParser(description="Analyze OVERDRIVE E3-01 power cross-validation data.")
    parser.add_argument("--powermetrics-plist", required=True)
    parser.add_argument("--overdrive-jsonl", required=True)
    parser.add_argument("--benchmark-dir", required=False)
    parser.add_argument("--pre-config", required=False)
    parser.add_argument("--post-config", required=False)
    parser.add_argument("--benchmark-start-utc", required=False, help="ISO8601 UTC start of benchmark launch window")
    parser.add_argument("--benchmark-end-utc", required=False, help="ISO8601 UTC end of benchmark window")
    parser.add_argument("--out-json", required=True)
    args = parser.parse_args()

    pm, anchor_meta = load_powermetrics_plist_stream(args.powermetrics_plist)
    od, od_meta = load_overdrive_jsonl_stream(args.overdrive_jsonl)

    bench_report = None
    bench_parse_error = None
    bench_ctx: Dict[str, Any] = {"complete_verified": False, "temporal_attribution_valid": False}
    if args.benchmark_dir and os.path.isdir(args.benchmark_dir):
        cli_run = ox.run_overdrive_cli(["bench", "parse", "--directory", args.benchmark_dir, "--format", "json"], repo_root=REPO_ROOT)
        if not cli_run["ok"]:
            bench_parse_error = {
                "error_type": cli_run["error_type"],
                "exit_code": cli_run["exit_code"],
                "stderr": cli_run["stderr"],
                "stdout": cli_run["stdout"],
            }
        else:
            try:
                bench_report = json.loads(cli_run["stdout"])
            except ValueError as exc:
                bench_parse_error = {
                    "error_type": "invalid_json_output",
                    "exit_code": 0,
                    "stderr": f"Invalid JSON from overdrive bench parse: {exc}",
                    "stdout": cli_run["stdout"][:500],
                }

        if bench_report is not None:
            comp_ok = bench_report.get("completeness_status") == "complete_verified"
            fstats = bench_report.get("frame_stats") or {}
            dur_s = fstats.get("total_duration_s")
            bench_ctx["complete_verified"] = comp_ok
            bench_ctx["benchmark_duration_s"] = dur_s
            bench_ctx["recorded_frame_count"] = fstats.get("recorded_frame_count")
            bench_ctx["rendered_frame_count"] = fstats.get("rendered_frame_count")
            bench_ctx["generated_frame_count"] = fstats.get("generated_frame_count")
            bench_ctx["presentation_frame_count"] = fstats.get("presentation_frame_count")
            bench_ctx["rendered_avg_fps"] = fstats.get("rendered_avg_fps")
            bench_ctx["presentation_avg_fps"] = fstats.get("presentation_avg_fps")
            bench_ctx["frame_generation_status"] = fstats.get("frame_generation_status")

            if args.benchmark_start_utc and args.benchmark_end_utc:
                bw0 = parse_iso_utc(args.benchmark_start_utc)
                bw1 = parse_iso_utc(args.benchmark_end_utc)
                bench_ctx["benchmark_window_utc"] = (bw0, bw1)
                bench_ctx["window_source"] = "explicit_launch_boundaries"
                bench_ctx["window_is_estimate"] = False
                bench_ctx["window_uncertainty_s"] = 0.0
                bench_ctx["temporal_attribution_valid"] = comp_ok and (bw1 > bw0)
            elif comp_ok and dur_s and os.path.isfile(os.path.join(args.benchmark_dir, "summary.json")):
                st_sum = os.stat(os.path.join(args.benchmark_dir, "summary.json"))
                st_csv_path = os.path.join(args.benchmark_dir, "frames.csv")
                st_csv = os.stat(st_csv_path) if os.path.isfile(st_csv_path) else None
                # File mtime indicates completion flush, NOT guaranteed exact frame-0 start without in-process hook
                bw1 = st_csv.st_mtime if st_csv is not None else st_sum.st_mtime
                bw0 = bw1 - float(dur_s)
                flush_skew_s = abs(st_sum.st_mtime - bw1)
                od_s0 = min(x["t_start"] for x in od)
                od_e1 = max(x["t_end"] for x in od)
                in_session = (bw1 >= od_s0) and (bw1 <= od_e1 + 15.0)
                bench_ctx["benchmark_window_utc"] = (bw0, bw1)
                bench_ctx["window_source"] = "estimated_from_file_mtime"
                bench_ctx["window_is_estimate"] = True
                bench_ctx["window_uncertainty_s"] = round(flush_skew_s + 1.0, 4)
                bench_ctx["window_uncertainty_note"] = (
                    "Benchmark start/end inferred from frames.csv/summary.json st_mtime minus duration; "
                    "subject to filesystem write-flush lag and collector boundary quantization uncertainty (~1s + flush skew)."
                )
                bench_ctx["benchmark_window_iso"] = {
                    "estimated_start_utc": datetime.fromtimestamp(bw0, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ"),
                    "artifact_flush_end_utc": datetime.fromtimestamp(bw1, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ"),
                    "summary_mtime_utc": datetime.fromtimestamp(st_sum.st_mtime, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ"),
                    "summary_vs_csv_flush_skew_s": flush_skew_s,
                }
                bench_ctx["temporal_attribution_valid"] = in_session

    cross = analyze_cross_validation(pm, od, pm_meta=anchor_meta, od_meta=od_meta, benchmark_context=bench_ctx)
    cross["anchor_sensitivity"] = compute_anchor_sensitivity(args.powermetrics_plist, args.overdrive_jsonl, anchor_meta, bench_ctx)

    # Compute separate rendered-frame vs presentation-frame CPU+GPU efficiency ONLY if all gates pass
    cpu_v = cross["cpu_validation"]["verdict"]
    gpu_v = cross["gpu_validation"]["verdict"]
    cpu_bw = cross["cpu_validation"].get("benchmark_window_agreement")
    gpu_bw = cross["gpu_validation"].get("benchmark_window_agreement")
    efficiency_report: Dict[str, Any] = {
        "computed": False,
        "reason": None,
        "scope_note": "CPU+GPU hardware domains only (excludes ANE, DRAM/SoC uncore, display, and wall power).",
        "rendered_frame_efficiency": None,
        "presentation_frame_efficiency": None,
    }
    if (
        bench_parse_error is None
        and bench_ctx.get("complete_verified")
        and bench_ctx.get("temporal_attribution_valid")
        and cpu_v == "CROSS_VALIDATED_ON_TESTED_CYBERPUNK_LOAD"
        and gpu_v == "CROSS_VALIDATED_ON_TESTED_CYBERPUNK_LOAD"
        and cpu_bw is not None
        and gpu_bw is not None
        and bench_ctx.get("rendered_frame_count")
        and bench_ctx.get("presentation_frame_count")
    ):
        rend_n = float(bench_ctx["rendered_frame_count"])
        pres_n = float(bench_ctx["presentation_frame_count"])
        cov_frac_cpu = cross["cpu_validation"]["coverage"]["benchmark_coverage_fraction"]
        cov_frac_gpu = cross["gpu_validation"]["coverage"]["benchmark_coverage_fraction"]
        # Only compute efficiency if telemetry covered at least 95% of benchmark duration cleanly
        if cov_frac_cpu >= 0.95 and cov_frac_gpu >= 0.95:
            pm_comb_j = float(cpu_bw["pm_joules"]) + float(gpu_bw["pm_joules"])
            od_comb_j = float(cpu_bw["od_joules"]) + float(gpu_bw["od_joules"])
            efficiency_report["computed"] = True
            efficiency_report["is_estimate"] = bool(bench_ctx.get("window_is_estimate", True))
            efficiency_report["estimate_classification"] = (
                "estimated_from_file_mtime_window" if bench_ctx.get("window_is_estimate", True) else "direct_boundary_measured"
            )
            efficiency_report["window_uncertainty_s"] = bench_ctx.get("window_uncertainty_s")
            efficiency_report["rendered_frame_efficiency"] = {
                "is_estimate": bool(bench_ctx.get("window_is_estimate", True)),
                "rendered_frame_count": int(rend_n),
                "pm_cpu_gpu_j_per_rendered_frame": pm_comb_j / rend_n,
                "od_cpu_gpu_j_per_rendered_frame": od_comb_j / rend_n,
                "pm_cpu_j_per_rendered_frame": float(cpu_bw["pm_joules"]) / rend_n,
                "pm_gpu_j_per_rendered_frame": float(gpu_bw["pm_joules"]) / rend_n,
                "rendered_frames_per_joule_pm": rend_n / pm_comb_j,
                "rendered_frames_per_joule_od": rend_n / od_comb_j,
            }
            efficiency_report["presentation_frame_efficiency"] = {
                "is_estimate": bool(bench_ctx.get("window_is_estimate", True)),
                "presentation_frame_count": int(pres_n),
                "generated_frame_count": bench_ctx.get("generated_frame_count"),
                "frame_generation_status": bench_ctx.get("frame_generation_status"),
                "pm_cpu_gpu_j_per_presented_frame": pm_comb_j / pres_n,
                "od_cpu_gpu_j_per_presented_frame": od_comb_j / pres_n,
                "presented_frames_per_joule_pm": pres_n / pm_comb_j,
                "presented_frames_per_joule_od": pres_n / od_comb_j,
            }
        else:
            efficiency_report["reason"] = f"benchmark_coverage_below_95pct(cpu={cov_frac_cpu:.3f}, gpu={cov_frac_gpu:.3f})"
    else:
        if bench_parse_error is not None:
            efficiency_report["reason"] = "benchmark_parser_failed"
        elif not bench_ctx.get("complete_verified"):
            efficiency_report["reason"] = "benchmark_not_complete_verified"
        else:
            efficiency_report["reason"] = f"power_cross_validation_not_passed(cpu={cpu_v}, gpu={gpu_v})"

    config_status = None
    if args.pre_config and args.post_config:
        pre_s = ox.capture_cyberpunk_config_snapshot(args.pre_config)
        post_s = ox.capture_cyberpunk_config_snapshot(args.post_config)
        diffs = ox.diff_config_snapshots(pre_s, post_s)
        config_status = {
            "pre_canonical_sha256": pre_s["canonical_settings_sha256"],
            "post_canonical_sha256": post_s["canonical_settings_sha256"],
            "config_immutable": pre_s["canonical_settings_sha256"] == post_s["canonical_settings_sha256"],
            "diffs": diffs,
            "fsr3_frame_generation_enabled": pre_s["summary"].get("fsr3_frame_generation"),
            "frame_generation_mode": pre_s["summary"].get("frame_generation"),
            "resolution": pre_s["summary"].get("resolution"),
            "resolution_scaling": pre_s["summary"].get("resolution_scaling"),
        }

    result = {
        "experiment_id": "E3-01",
        "analyzed_at_utc": ox.utc_now_iso(),
        "analysis_status": "BENCHMARK_PARSE_FAILED" if bench_parse_error is not None else "COMPLETE",
        "energy_integration_methodology": (
            "Direct counter/interval integration only (IOReport W * interval_s; powermetrics processor W * elapsed_ns/1e9). "
            "Trapezoidal interpolation was NOT applied."
        ),
        "frame_semantics_note": (
            "FSR3 Frame Generation accounts for 2 presented frames per rendered CSV row when enabled and verified "
            "by summary metadata and 'FSR3 Frame Generation (ms)'. Rendered efficiency and presentation efficiency "
            "are kept strictly separate and withheld unless all cross-validation gates pass."
        ),
        "limitations": [
            "Software sensor cross-validation only (IOReport private Energy Model vs Apple powermetrics sampler).",
            "Does not establish physical wall-outlet power calibration or transferability to unmeasured hardware/OS builds.",
        ],
        "config_status": config_status,
        "benchmark_parse": bench_report,
        "benchmark_parse_error": bench_parse_error,
        "benchmark_context": bench_ctx,
        "efficiency_metrics": efficiency_report,
        "cross_validation": cross,
    }

    os.makedirs(os.path.dirname(args.out_json), exist_ok=True)
    with open(args.out_json, "w", encoding="utf-8") as f:
        json.dump(result, f, indent=2)
    print(f"E3-01 analysis written to {args.out_json}")
    print(f"CPU verdict: {cross['cpu_validation']['verdict']} | GPU verdict: {cross['gpu_validation']['verdict']}")


if __name__ == "__main__":
    main()
