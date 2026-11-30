#!/usr/bin/env python3
import json
import math
import os
import resource
import subprocess
import sys
import time

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
REPO_ROOT = os.path.dirname(SCRIPT_DIR)
BIN = os.path.join(REPO_ROOT, ".build", "release", "overdrive")
OUT_JSON = os.path.join(REPO_ROOT, "phase-2", "evidence", "overhead", "sustained_overhead_report.json")
RAW_DIR = os.path.join(REPO_ROOT, "phase-2", "evidence", "overhead")


def run_test(name: str, args: list, expected_samples: int, save_raw_filename: str | None = None) -> dict:
    if not os.path.isfile(BIN):
        raise FileNotFoundError(f"Release binary missing at {BIN}")

    t0 = time.monotonic()
    r0 = resource.getrusage(resource.RUSAGE_CHILDREN)
    proc = subprocess.Popen([BIN] + args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    stdout, stderr = proc.communicate()
    t1 = time.monotonic()
    r1 = resource.getrusage(resource.RUSAGE_CHILDREN)

    wall_s = t1 - t0
    child_user_s = r1.ru_utime - r0.ru_utime
    child_sys_s = r1.ru_stime - r0.ru_stime
    child_cpu_pct_1core = ((child_user_s + child_sys_s) / wall_s) * 100.0 if wall_s > 0 else 0.0

    if save_raw_filename:
        os.makedirs(RAW_DIR, exist_ok=True)
        with open(os.path.join(RAW_DIR, save_raw_filename), "w", encoding="utf-8") as rf:
            rf.write(stdout)

    lines = [l for l in stdout.splitlines() if l.strip()]
    cpu_1c, fp_mb, rss_mb, lat_ms = [], [], [], []
    missed = 0
    thermal_states = set()

    for l in lines:
        obj = json.loads(l)
        lat_ms.append(obj["sampling_duration_ms"])
        if obj.get("missed_deadline"):
            missed += 1
        for m in obj["metrics"]:
            if m["metric"] == "self.cpu.utilization_one_core" and m["value"] is not None:
                cpu_1c.append(m["value"])
            elif m["metric"] == "self.memory.phys_footprint" and m["value"] is not None:
                fp_mb.append(m["value"] / 1048576.0)
            elif m["metric"] == "self.memory.resident" and m["value"] is not None:
                rss_mb.append(m["value"] / 1048576.0)
            elif m["metric"] == "thermal.state" and m["value"] is not None:
                thermal_states.add(m["value"])

    complete = (proc.returncode == 0 and len(lines) == expected_samples)

    s_lat = sorted(lat_ms)
    def pct(arr, p):
        if not arr:
            return None
        idx = (p / 100.0) * (len(arr) - 1)
        lo, hi = int(math.floor(idx)), int(math.ceil(idx))
        return arr[lo] * (1 - (idx - lo)) + arr[hi] * (idx - lo)

    return {
        "name": name,
        "status": "COMPLETE" if complete else "INCOMPLETE_OR_FAILED",
        "expected_samples": expected_samples,
        "samples_captured": len(lines),
        "args": args,
        "exit_code": proc.returncode,
        "stderr": stderr.strip(),
        "wall_seconds": round(wall_s, 3),
        "output_bytes": len(stdout.encode("utf-8")),
        "process_rusage_user_s": round(child_user_s, 4),
        "process_rusage_sys_s": round(child_sys_s, 4),
        "process_rusage_cpu_1core_pct": round(child_cpu_pct_1core, 4),
        "self_reported_cpu_1core_avg_pct": round(sum(cpu_1c) / len(cpu_1c), 4) if cpu_1c else None,
        "self_reported_cpu_1core_steady_avg_pct": round(sum(cpu_1c[1:]) / len(cpu_1c[1:]), 4) if len(cpu_1c) > 1 else None,
        "self_reported_cpu_1core_max_pct": round(max(cpu_1c), 4) if cpu_1c else None,
        "phys_footprint_first_mb": round(fp_mb[0], 3) if fp_mb else None,
        "phys_footprint_last_mb": round(fp_mb[-1], 3) if fp_mb else None,
        "phys_footprint_peak_mb": round(max(fp_mb), 3) if fp_mb else None,
        "phys_footprint_delta_after_warmup_mb": round(fp_mb[-1] - fp_mb[min(5, len(fp_mb) - 1)], 3) if len(fp_mb) > 5 else None,
        "rss_last_mb": round(rss_mb[-1], 3) if rss_mb else None,
        "latency_median_ms": round(pct(s_lat, 50), 3),
        "latency_p95_ms": round(pct(s_lat, 95), 3) if len(s_lat) >= 20 else None,
        "latency_max_ms": round(max(s_lat), 3) if s_lat else None,
        "missed_deadlines": missed,
        "thermal_states_observed": sorted(thermal_states),
    }


def main():
    results = [
        run_test("default_1hz_120s", ["telemetry", "--interval-ms", "1000", "--samples", "120", "--format", "jsonl"], 120, "raw_default_1hz_120s.jsonl"),
        run_test("experimental_power_1hz_120s", ["telemetry", "--experimental-power", "--interval-ms", "1000", "--samples", "120", "--format", "jsonl"], 120, "raw_experimental_power_1hz_120s.jsonl"),
        run_test("sweep_250ms_40", ["telemetry", "--interval-ms", "250", "--samples", "40", "--format", "jsonl"], 40),
        run_test("sweep_500ms_20", ["telemetry", "--interval-ms", "500", "--samples", "20", "--format", "jsonl"], 20),
        run_test("sweep_2000ms_5", ["telemetry", "--interval-ms", "2000", "--samples", "5", "--format", "jsonl"], 5),
        run_test("sweep_5000ms_3", ["telemetry", "--interval-ms", "5000", "--samples", "3", "--format", "jsonl"], 3),
    ]

    bench_dir = os.path.expanduser(
        "~/Library/Containers/com.cdprojektred.cyberpunk/Data/Library/Application Support/CD Projekt Red/Cyberpunk 2077/benchmarkResults/benchmark_2026-11-15_15-09-42"
    )
    bench_timing = None
    if os.path.isdir(bench_dir):
        t_sw0 = time.monotonic()
        sw_proc = subprocess.run([BIN, "bench", "parse", "--directory", bench_dir, "--format", "json"], capture_output=True, text=True)
        t_sw1 = time.monotonic()

        py_script = os.path.join(REPO_ROOT, "milestone-0", "probes", "cyberpunk_bench_parser_v2.py")
        t_py0 = time.monotonic()
        py_proc = subprocess.run(["python3", "-B", py_script], capture_output=True, text=True)
        t_py1 = time.monotonic()

        bench_timing = {
            "status": "COMPLETE" if (sw_proc.returncode == 0 and py_proc.returncode == 0) else "FAILED",
            "swift_release_wall_ms": round((t_sw1 - t_sw0) * 1000.0, 2),
            "swift_exit": sw_proc.returncode,
            "python_wall_ms": round((t_py1 - t_py0) * 1000.0, 2),
            "python_exit": py_proc.returncode,
        }
    else:
        bench_timing = {"status": "SKIPPED_MISSING_FIXTURE"}

    all_complete = all(r["status"] == "COMPLETE" for r in results)
    report = {
        "overall_status": "COMPLETE" if all_complete else "INCOMPLETE_OR_FAILED",
        "sustained_tests": results,
        "benchmark_parse_timing": bench_timing,
    }

    with open(OUT_JSON, "w", encoding="utf-8") as f:
        json.dump(report, f, indent=2)

    if not all_complete:
        print("OVERHEAD_REPORT_INCOMPLETE", file=sys.stderr)
        sys.exit(1)
    print("OVERHEAD_REPORT_COMPLETE")


if __name__ == "__main__":
    main()
