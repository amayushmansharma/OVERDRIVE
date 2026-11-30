import csv
import json
import math
import os
import time
from typing import Any, Dict, List, Optional, Tuple


class BenchmarkParseError(ValueError):
    """Structured error raised on malformed, invalid, or incomplete benchmark data."""
    pass


def _is_strict_int(val: Any) -> bool:
    return isinstance(val, int) and not isinstance(val, bool)


def _is_strict_number(val: Any) -> bool:
    return isinstance(val, (int, float)) and not isinstance(val, bool) and math.isfinite(float(val))


def percentile_sorted(sorted_vals: List[float], p: float) -> float:
    """Linear-interpolated percentile (0 <= p <= 100) on non-empty sorted list."""
    n = len(sorted_vals)
    if n == 0:
        raise BenchmarkParseError("Empty dataset")
    if n == 1:
        return sorted_vals[0]
    idx = (p / 100.0) * (n - 1)
    lo = int(math.floor(idx))
    hi = int(math.ceil(idx))
    frac = idx - lo
    return sorted_vals[lo] * (1.0 - frac) + sorted_vals[hi] * frac


def check_file_stability(path: str, settle_wait_s: float = 0.05) -> Tuple[int, float]:
    """Verify file exists, is readable, and its size/mtime do not change during a short window."""
    if not os.path.exists(path):
        raise BenchmarkParseError(f"File not found: {path}")
    try:
        st1 = os.stat(path)
        time.sleep(settle_wait_s)
        st2 = os.stat(path)
    except OSError as e:
        raise BenchmarkParseError(f"Cannot stat file {path}: {e}")
    if st1.st_size != st2.st_size or st1.st_mtime_ns != st2.st_mtime_ns:
        raise BenchmarkParseError(f"File is actively changing during read: {path}")
    return st2.st_size, st2.st_mtime_ns


def parse_frames_csv_v2(path: str, min_frames: int = 10, check_stability: bool = True) -> Dict[str, Any]:
    if check_stability:
        check_file_stability(path)

    try:
        with open(path, "r", encoding="utf-8", errors="strict", newline="") as f:
            raw_text = f.read()
    except UnicodeDecodeError as e:
        raise BenchmarkParseError(f"Unsupported encoding (expected UTF-8): {e}")
    except OSError as e:
        raise BenchmarkParseError(f"Cannot read CSV {path}: {e}")

    if not raw_text.strip():
        raise BenchmarkParseError("Empty CSV file")

    lines = raw_text.splitlines()
    try:
        reader = csv.reader(lines, strict=True)
        rows = list(reader)
    except csv.Error as e:
        raise BenchmarkParseError(f"Malformed CSV quoting/structure: {e}")

    if not rows:
        raise BenchmarkParseError("Missing CSV header")

    raw_header = rows[0]
    if len(raw_header) != len(set(raw_header)):
        raise BenchmarkParseError(f"Duplicate raw header columns: {raw_header}")

    norm_header = [c.strip() for c in raw_header]
    if len(norm_header) != len(set(norm_header)):
        raise BenchmarkParseError(f"Duplicate normalized header columns: {norm_header}")

    if "Frame index" not in norm_header or "Frame time (ms)" not in norm_header:
        raise BenchmarkParseError(f"Missing required columns; found: {norm_header}")

    idx_col = norm_header.index("Frame index")
    ft_col = norm_header.index("Frame time (ms)")
    expected_ncols = len(norm_header)

    frame_times: List[float] = []
    expected_idx = 0

    for row_num, row in enumerate(rows[1:], start=2):
        if len(row) < expected_ncols:
            raise BenchmarkParseError(f"Row {row_num} has missing fields ({len(row)} < {expected_ncols})")
        if len(row) > expected_ncols:
            raise BenchmarkParseError(f"Row {row_num} has unexpected extra fields ({len(row)} > {expected_ncols})")

        raw_idx = row[idx_col].strip()
        raw_ft = row[ft_col].strip()
        if not raw_idx or not raw_ft:
            raise BenchmarkParseError(f"Empty required value at row {row_num}")

        if raw_idx.lower() in ("true", "false"):
            raise BenchmarkParseError(f"Boolean not allowed for frame index at row {row_num}")
        try:
            idx = int(raw_idx)
        except ValueError as e:
            raise BenchmarkParseError(f"Invalid integer frame index '{raw_idx}' at row {row_num}: {e}")

        if idx < 0 or idx > 10_000_000:
            raise BenchmarkParseError(f"Out-of-range frame index {idx} at row {row_num}")
        if idx != expected_idx:
            raise BenchmarkParseError(f"Frame index continuity violation at row {row_num}: expected {expected_idx}, got {idx}")
        expected_idx += 1

        if raw_ft.lower() in ("true", "false"):
            raise BenchmarkParseError(f"Boolean not allowed for frame time at row {row_num}")
        try:
            ft = float(raw_ft)
        except ValueError as e:
            raise BenchmarkParseError(f"Invalid numeric frame time '{raw_ft}' at row {row_num}: {e}")

        if not math.isfinite(ft) or ft <= 0.0:
            raise BenchmarkParseError(f"Invalid frame time ({ft} ms) at row {row_num}")

        frame_times.append(ft)

    n = len(frame_times)
    if n < min_frames:
        raise BenchmarkParseError(f"Insufficient samples: {n} (minimum {min_frames} required)")

    total_ms = math.fsum(frame_times)
    total_s = total_ms / 1000.0
    if not math.isfinite(total_s) or total_s <= 0.0:
        raise BenchmarkParseError("Non-finite or non-positive total duration")

    avg_fps = n / total_s
    mean_ft = total_ms / n
    variance = math.fsum((x - mean_ft) ** 2 for x in frame_times) / n
    stddev = math.sqrt(variance)

    s_ft = sorted(frame_times)
    median_ft = percentile_sorted(s_ft, 50.0)
    p95_ft = percentile_sorted(s_ft, 95.0)
    p99_ft = percentile_sorted(s_ft, 99.0)
    p999_ft = percentile_sorted(s_ft, 99.9)

    one_pct_low_reciprocal = 1000.0 / p99_ft
    point_one_pct_low_reciprocal = 1000.0 / p999_ft

    k_1pct = max(1, int(math.ceil(0.01 * n)))
    slowest_1pct_mean_ft = math.fsum(s_ft[-k_1pct:]) / k_1pct
    one_pct_low_slowest_mean = 1000.0 / slowest_1pct_mean_ft

    k_01pct = max(1, int(math.ceil(0.001 * n)))
    slowest_01pct_mean_ft = math.fsum(s_ft[-k_01pct:]) / k_01pct
    point_one_pct_low_slowest_mean = 1000.0 / slowest_01pct_mean_ft

    stutter_threshold_ms = 2.0 * median_ft
    stutter_count_2x_median = sum(1 for x in frame_times if x > stutter_threshold_ms)

    derived = [
        avg_fps, mean_ft, variance, stddev, median_ft, p95_ft, p99_ft, p999_ft,
        one_pct_low_reciprocal, one_pct_low_slowest_mean,
        point_one_pct_low_reciprocal, point_one_pct_low_slowest_mean,
    ]
    if not all(math.isfinite(v) for v in derived):
        raise BenchmarkParseError("Non-finite aggregate metric produced")

    return {
        "frame_count": n,
        "total_duration_s": total_s,
        "avg_fps": avg_fps,
        "min_frame_time_ms": s_ft[0],
        "max_frame_time_ms": s_ft[-1],
        "min_instantaneous_reciprocal_fps": 1000.0 / s_ft[-1],
        "max_instantaneous_reciprocal_fps": 1000.0 / s_ft[0],
        "mean_frame_time_ms": mean_ft,
        "median_frame_time_ms": median_ft,
        "p95_frame_time_ms": p95_ft,
        "p99_frame_time_ms": p99_ft,
        "p999_frame_time_ms": p999_ft,
        "stddev_ms": stddev,
        "variance_ms2": variance,
        "one_pct_low_fps_reciprocal_p99": one_pct_low_reciprocal,
        "one_pct_low_fps_slowest_1pct_mean": one_pct_low_slowest_mean,
        "point_one_pct_low_fps_reciprocal_p999": point_one_pct_low_reciprocal,
        "point_one_pct_low_fps_slowest_01pct_mean": point_one_pct_low_slowest_mean,
        "sufficient_for_1pct_low": n >= 100,
        "sufficient_for_01pct_low": n >= 1000,
        "stutter_threshold_2x_median_ms": stutter_threshold_ms,
        "stutter_count_2x_median": stutter_count_2x_median,
    }


def _reject_duplicate_keys(pairs: List[Tuple[str, Any]]) -> Dict[str, Any]:
    out: Dict[str, Any] = {}
    for k, v in pairs:
        if k in out:
            raise BenchmarkParseError(f"Duplicate JSON key: '{k}'")
        out[k] = v
    return out


def _reject_nonstandard_constant(val: str) -> Any:
    raise BenchmarkParseError(f"Non-standard JSON constant not allowed: {val}")


def parse_summary_json_v2(path: str, check_stability: bool = True) -> Dict[str, Any]:
    if check_stability:
        check_file_stability(path)

    try:
        with open(path, "r", encoding="utf-8", errors="strict") as f:
            data = json.load(
                f,
                object_pairs_hook=_reject_duplicate_keys,
                parse_constant=_reject_nonstandard_constant,
            )
    except (UnicodeDecodeError, json.JSONDecodeError, OSError) as e:
        raise BenchmarkParseError(f"Invalid summary JSON: {e}")

    if not isinstance(data, dict):
        raise BenchmarkParseError("JSON root must be an object")
    if data.get("RootType") != "worldBenchmarkSummary":
        raise BenchmarkParseError(f"Unsupported RootType: {data.get('RootType')}")
    d = data.get("Data")
    if not isinstance(d, dict):
        raise BenchmarkParseError("Missing or non-object 'Data' field")

    for k in ("averageFps", "minFps", "maxFps", "time"):
        if k not in d or not _is_strict_number(d[k]):
            raise BenchmarkParseError(f"Missing or invalid numeric field '{k}'")
        if float(d[k]) <= 0.0:
            raise BenchmarkParseError(f"Field '{k}' must be positive, got {d[k]}")

    if "frameNumber" not in d or not _is_strict_int(d["frameNumber"]) or d["frameNumber"] <= 0:
        raise BenchmarkParseError(f"Field 'frameNumber' must be a positive integer, got {d.get('frameNumber')}")

    if not (float(d["minFps"]) <= float(d["averageFps"]) <= float(d["maxFps"])):
        raise BenchmarkParseError(
            f"Invalid FPS ordering: min={d['minFps']}, avg={d['averageFps']}, max={d['maxFps']}"
        )

    return d


def analyze_benchmark_dir_v2(bench_dir: str, check_stability: bool = True) -> Dict[str, Any]:
    csv_path = os.path.join(bench_dir, "frames.csv")
    sum_path = os.path.join(bench_dir, "summary.json")

    csv_res = parse_frames_csv_v2(csv_path, check_stability=check_stability)
    if not os.path.exists(sum_path):
        return {
            "completeness_status": "STANDALONE_UNVERIFIED",
            "csv_metrics": csv_res,
            "summary_metrics": None,
        }

    sum_res = parse_summary_json_v2(sum_path, check_stability=check_stability)
    n = csv_res["frame_count"]
    if n != sum_res["frameNumber"]:
        raise BenchmarkParseError(
            f"Incomplete/inconsistent benchmark: CSV frames={n} != summary.frameNumber={sum_res['frameNumber']}"
        )

    # Justified cumulative rounding bound: 2-decimal CSV ms => +/- 0.005 ms per frame
    duration_tol_s = (0.005 * n) / 1000.0 + 0.005
    dur_diff_s = abs(csv_res["total_duration_s"] - float(sum_res["time"]))
    if dur_diff_s > duration_tol_s:
        raise BenchmarkParseError(
            f"Duration mismatch ({dur_diff_s:.6f}s) exceeds justified rounding tolerance ({duration_tol_s:.6f}s)"
        )

    # Propagated FPS tolerance from duration_tol_s
    fps_tol = csv_res["avg_fps"] * (duration_tol_s / csv_res["total_duration_s"]) + 0.01
    fps_diff = abs(csv_res["avg_fps"] - float(sum_res["averageFps"]))
    if fps_diff > fps_tol:
        raise BenchmarkParseError(
            f"Average FPS mismatch ({fps_diff:.6f}) exceeds tolerance ({fps_tol:.6f})"
        )

    return {
        "completeness_status": "COMPLETE_VERIFIED",
        "duration_tolerance_s": duration_tol_s,
        "duration_diff_s": dur_diff_s,
        "fps_tolerance": fps_tol,
        "fps_diff": fps_diff,
        "csv_metrics": csv_res,
        "summary_metrics": {
            "gameVersion": sum_res.get("gameVersion"),
            "renderWidth": sum_res.get("renderWidth"),
            "renderHeight": sum_res.get("renderHeight"),
            "game_reported_average_fps": sum_res["averageFps"],
            "game_reported_min_fps": sum_res["minFps"],
            "game_reported_max_fps": sum_res["maxFps"],
            "game_reported_time_s": sum_res["time"],
            "game_reported_frame_number": sum_res["frameNumber"],
        },
    }


if __name__ == "__main__":
    base = os.path.expanduser(
        "~/Library/Containers/com.cdprojektred.cyberpunk/Data/Library/Application Support/CD Projekt Red/Cyberpunk 2077/benchmarkResults/benchmark_2026-11-15_15-09-42"
    )
    res = analyze_benchmark_dir_v2(base, check_stability=True)
    print(json.dumps(res, indent=2))
