import csv, json, math, os, sys
from typing import Dict, List, Any

class BenchmarkParseError(ValueError):
    pass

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

def parse_frames_csv(path: str) -> Dict[str, Any]:
    if not os.path.exists(path):
        raise BenchmarkParseError(f"File not found: {path}")
    frame_times: List[float] = []
    prev_idx = None
    with open(path, "r", encoding="utf-8", newline="") as f:
        reader = csv.DictReader(f)
        if not reader.fieldnames:
            raise BenchmarkParseError("Empty CSV or missing header")
        # Normalize header whitespace
        fields = [c.strip() for c in reader.fieldnames]
        if "Frame index" not in fields or "Frame time (ms)" not in fields:
            raise BenchmarkParseError(f"Missing required columns; found: {fields}")
        for row_num, raw_row in enumerate(reader, start=2):
            row = {k.strip(): (v.strip() if v is not None else "") for k, v in raw_row.items() if k is not None}
            try:
                idx = int(row["Frame index"])
                ft = float(row["Frame time (ms)"])
            except (ValueError, KeyError) as e:
                raise BenchmarkParseError(f"Invalid numeric value at row {row_num}: {e}")
            if not math.isfinite(ft) or ft <= 0.0:
                raise BenchmarkParseError(f"Invalid frame time ({ft} ms) at row {row_num}")
            if prev_idx is not None and idx <= prev_idx:
                raise BenchmarkParseError(f"Duplicate or out-of-order frame index {idx} after {prev_idx} at row {row_num}")
            prev_idx = idx
            frame_times.append(ft)

    n = len(frame_times)
    if n < 10:
        raise BenchmarkParseError(f"Insufficient samples: {n} (minimum 10 required)")

    total_ms = sum(frame_times)
    total_s = total_ms / 1000.0
    avg_fps = n / total_s  # Exact total frames / total elapsed time (not mean of 1000/ft)
    mean_ft = total_ms / n
    variance = sum((x - mean_ft) ** 2 for x in frame_times) / n
    stddev = math.sqrt(variance)

    s_ft = sorted(frame_times)
    median_ft = percentile_sorted(s_ft, 50.0)
    p95_ft = percentile_sorted(s_ft, 95.0)
    p99_ft = percentile_sorted(s_ft, 99.0)
    p999_ft = percentile_sorted(s_ft, 99.9)

    # Method explicitly defined: Reciprocal of high-percentile frame time (1000 / P99_ft)
    one_pct_low_reciprocal = 1000.0 / p99_ft
    point_one_pct_low_reciprocal = 1000.0 / p999_ft

    # Alternative method explicitly defined: Mean FPS of slowest 1% of frames (1000 / mean(top_1pct_slowest_ft))
    k_1pct = max(1, int(math.ceil(0.01 * n)))
    slowest_1pct_mean_ft = sum(s_ft[-k_1pct:]) / k_1pct
    one_pct_low_slowest_mean = 1000.0 / slowest_1pct_mean_ft

    stutter_threshold_ms = 2.0 * median_ft
    stutter_count = sum(1 for x in frame_times if x > stutter_threshold_ms)

    return {
        "frame_count": n,
        "total_duration_s": total_s,
        "avg_fps": avg_fps,
        "min_frame_time_ms": s_ft[0],
        "max_frame_time_ms": s_ft[-1],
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
        "stutter_threshold_ms": stutter_threshold_ms,
        "stutter_count": stutter_count,
    }

def parse_summary_json(path: str) -> Dict[str, Any]:
    if not os.path.exists(path):
        raise BenchmarkParseError(f"File not found: {path}")
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)
    if data.get("RootType") != "worldBenchmarkSummary" or "Data" not in data:
        raise BenchmarkParseError("Unsupported or malformed summary.json root structure")
    d = data["Data"]
    required = ["averageFps", "minFps", "maxFps", "time", "frameNumber"]
    for k in required:
        if k not in d or not isinstance(d[k], (int, float)):
            raise BenchmarkParseError(f"Missing or invalid required field: {k}")
    return d

if __name__ == "__main__":
    base = os.path.expanduser("~/Library/Containers/com.cdprojektred.cyberpunk/Data/Library/Application Support/CD Projekt Red/Cyberpunk 2077/benchmarkResults/benchmark_2026-11-15_15-09-42")
    csv_res = parse_frames_csv(os.path.join(base, "frames.csv"))
    sum_res = parse_summary_json(os.path.join(base, "summary.json"))
    print("=== PARSED frames.csv ===")
    print(json.dumps(csv_res, indent=2))
    print("\n=== CROSS-VALIDATION vs summary.json ===")
    print(f"summary.frameNumber={sum_res['frameNumber']} vs csv.frame_count={csv_res['frame_count']}")
    print(f"summary.time={sum_res['time']:.6f}s vs csv.total_duration_s={csv_res['total_duration_s']:.6f}s (diff={abs(sum_res['time']-csv_res['total_duration_s']):.6f}s)")
    print(f"summary.averageFps={sum_res['averageFps']:.6f} vs csv.avg_fps={csv_res['avg_fps']:.6f} (diff={abs(sum_res['averageFps']-csv_res['avg_fps']):.6f})")
    print(f"summary.minFps={sum_res['minFps']:.6f} vs 1000/max_ft={1000.0/csv_res['max_frame_time_ms']:.6f}")
    print(f"summary.maxFps={sum_res['maxFps']:.6f} vs 1000/min_ft={1000.0/csv_res['min_frame_time_ms']:.6f}")
