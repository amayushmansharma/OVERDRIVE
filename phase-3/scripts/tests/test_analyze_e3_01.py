#!/usr/bin/env python3
import json
import os
import plistlib
import sys
import tempfile
import unittest
from datetime import datetime, timedelta, timezone

SCRIPTS_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, SCRIPTS_DIR)

import analyze_e3_01 as a31


def _make_aligned_stream_pair(
    n_samples: int = 20,
    start_dt: datetime = datetime(2026, 11, 30, 14, 15, 0, tzinfo=timezone.utc),
    pm_offset_s: float = 0.43,
    gpu_w_fn=None,
    cpu_w_fn=None,
    pm_scale: float = 1.02,
    omit_od_indices=None,
    duplicate_od_index=None,
    invalid_od_gpu_indices=None,
    corrupt_pm_last_date: bool = False,
):
    omit_od_indices = set(omit_od_indices or [])
    invalid_od_gpu_indices = set(invalid_od_gpu_indices or [])
    if gpu_w_fn is None:
        gpu_w_fn = lambda s: 20.0 if 5.0 <= s < 17.0 else 1.0
    if cpu_w_fn is None:
        cpu_w_fn = lambda s: 10.0 if 5.0 <= s < 17.0 else 2.0

    od_lines = []
    for k in range(1, n_samples + 1):
        idx = k - 1
        if idx in omit_od_indices:
            continue
        t_end = start_dt + timedelta(seconds=k)
        s_mid = float(k) - 0.5
        cw = float(cpu_w_fn(s_mid))
        gw = float(gpu_w_fn(s_mid))
        metrics = [
            {"metric": "power.cpu.experimental", "value": cw, "interval_s": 1.0, "availability": "experimental"},
            {
                "metric": "power.gpu.experimental",
                "value": None if idx in invalid_od_gpu_indices else gw,
                "interval_s": 1.0,
                "availability": "invalid_measurement" if idx in invalid_od_gpu_indices else "experimental",
            },
            {"metric": "thermal.state", "value": "nominal"},
        ]
        line = json.dumps({
            "sample_index": idx,
            "wall_time_utc": t_end.strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z",
            "elapsed_interval_s": 1.0,
            "sampling_duration_ms": 2.5,
            "monotonic_timestamp_ns": 1_000_000_000_000 + k * 1_000_000_000,
            "missed_deadline": False,
            "metrics": metrics,
        })
        od_lines.append(line)
        if duplicate_od_index is not None and idx == duplicate_od_index:
            od_lines.append(line)

    pm_chunks = []
    cur = start_dt + timedelta(seconds=pm_offset_s)
    for k in range(n_samples):
        dt_s = 1.01
        t0_s = (cur - start_dt).total_seconds()
        t1_s = t0_s + dt_s
        cur = cur + timedelta(seconds=dt_s)

        # Piecewise midpoint integral approximation in 10 substeps
        steps = 20
        sub_dt = dt_s / steps
        tot_g = sum(gpu_w_fn(t0_s + (s + 0.5) * sub_dt) * sub_dt for s in range(steps))
        tot_c = sum(cpu_w_fn(t0_s + (s + 0.5) * sub_dt) * sub_dt for s in range(steps))
        mean_gw = (tot_g / dt_s) * pm_scale
        mean_cw = (tot_c / dt_s) * pm_scale

        ts_int = int(cur.timestamp())
        if corrupt_pm_last_date and k == n_samples - 1:
            ts_int += 5  # Breaks floor-inequality constraint L <= U cleanly

        pm_chunks.append(plistlib.dumps({
            "timestamp": datetime.fromtimestamp(ts_int, timezone.utc),
            "elapsed_ns": int(round(dt_s * 1e9)),
            "thermal_pressure": "Nominal",
            "processor": {
                "cpu_power": mean_cw * 1000.0,
                "gpu_power": mean_gw * 1000.0,
                "gpu_energy": mean_gw * dt_s * 1000.0,
                "ane_power": 0.0,
            },
            "gpu": {"gpu_energy": 99999.0},
        }))

    return od_lines, pm_chunks


class E301AnalyzerTests(unittest.TestCase):
    def _run_analysis(self, od_lines, pm_chunks, bench_ctx):
        with tempfile.TemporaryDirectory() as tmp:
            pm_path = os.path.join(tmp, "pm.plist")
            od_path = os.path.join(tmp, "od.jsonl")
            with open(pm_path, "wb") as f:
                f.write(b"\x00".join(pm_chunks))
            with open(od_path, "w", encoding="utf-8") as f:
                f.write("\n".join(od_lines))
            pm, pm_meta = a31.load_powermetrics_plist_stream(pm_path)
            od, od_meta = a31.load_overdrive_jsonl_stream(od_path)
            sens = a31.compute_anchor_sensitivity(pm_path, od_path, pm_meta, bench_ctx)
            res = a31.analyze_cross_validation(
                pm, od, pm_meta=pm_meta, od_meta=od_meta, benchmark_context=bench_ctx,
                min_active_windows_for_verdict=8, min_active_coverage_fraction=0.50, min_benchmark_duration_s=10.0,
            )
            res["anchor_sensitivity"] = sens
            return res

    def test_valid_complete_verified_benchmark_passes_and_computes_sensitivity(self):
        base = datetime(2026, 11, 30, 14, 15, 0, tzinfo=timezone.utc)
        od_lines, pm_chunks = _make_aligned_stream_pair(n_samples=20, start_dt=base, pm_offset_s=0.43)
        bench_ctx = {
            "complete_verified": True,
            "benchmark_duration_s": 12.0,
            "temporal_attribution_valid": True,
            "benchmark_window_utc": (base.timestamp() + 5.0, base.timestamp() + 17.0),
        }
        res = self._run_analysis(od_lines, pm_chunks, bench_ctx)
        self.assertTrue(res["powermetrics_anchor"]["floor_constraint_satisfied"])
        self.assertEqual(res["cpu_validation"]["verdict"], "CROSS_VALIDATED_ON_TESTED_CYBERPUNK_LOAD")
        self.assertEqual(res["gpu_validation"]["verdict"], "CROSS_VALIDATED_ON_TESTED_CYBERPUNK_LOAD")
        self.assertIsNotNone(res["cpu_validation"]["benchmark_window_agreement"])
        self.assertIsNotNone(res["anchor_sensitivity"])
        self.assertAlmostEqual(res["cpu_validation"]["coverage"]["shared_valid_pct"], 100.0, places=3)

    def test_benchmark_present_with_only_one_active_sample_rejected(self):
        base = datetime(2026, 11, 30, 14, 15, 0, tzinfo=timezone.utc)
        # Benchmark artifact claims 12s, but ONLY ONE 1s window exceeds 5W!
        od_lines, pm_chunks = _make_aligned_stream_pair(
            n_samples=20, start_dt=base,
            gpu_w_fn=lambda s: 18.0 if 10.0 <= s < 11.0 else 1.2,
            cpu_w_fn=lambda s: 8.0,
        )
        bench_ctx = {
            "complete_verified": True,
            "benchmark_duration_s": 12.0,
            "temporal_attribution_valid": True,
            "benchmark_window_utc": (base.timestamp() + 5.0, base.timestamp() + 17.0),
        }
        res = self._run_analysis(od_lines, pm_chunks, bench_ctx)
        self.assertEqual(res["cpu_validation"]["verdict"], "INCONCLUSIVE_INSUFFICIENT_ACTIVE_WORKLOAD")
        self.assertEqual(res["gpu_validation"]["verdict"], "INCONCLUSIVE_INSUFFICIENT_ACTIVE_WORKLOAD")

    def test_sustained_gpu_activity_without_benchmark_rejected(self):
        base = datetime(2026, 11, 30, 14, 15, 0, tzinfo=timezone.utc)
        # Heavy 20W GPU for 12s, but NO verified benchmark artifact
        od_lines, pm_chunks = _make_aligned_stream_pair(n_samples=20, start_dt=base)
        res = self._run_analysis(od_lines, pm_chunks, {"complete_verified": False, "temporal_attribution_valid": False})
        self.assertEqual(res["cpu_validation"]["verdict"], "INCONCLUSIVE_NO_BENCHMARK_ARTIFACT")
        self.assertEqual(res["gpu_validation"]["verdict"], "INCONCLUSIVE_NO_BENCHMARK_ARTIFACT")

    def test_unequal_cpu_gpu_energy_coverage_excluded_and_flagged(self):
        base = datetime(2026, 11, 30, 14, 15, 0, tzinfo=timezone.utc)
        # Drop 4 GPU readings in OVERDRIVE -> GPU shared valid coverage ~80% (<90%), while CPU remains ~100%!
        od_lines, pm_chunks = _make_aligned_stream_pair(
            n_samples=20, start_dt=base, invalid_od_gpu_indices={6, 7, 8, 9}
        )
        bench_ctx = {
            "complete_verified": True,
            "benchmark_duration_s": 12.0,
            "temporal_attribution_valid": True,
            "benchmark_window_utc": (base.timestamp() + 5.0, base.timestamp() + 17.0),
        }
        res = self._run_analysis(od_lines, pm_chunks, bench_ctx)
        cpu_cov = res["cpu_validation"]["coverage"]
        gpu_cov = res["gpu_validation"]["coverage"]
        self.assertAlmostEqual(cpu_cov["shared_valid_pct"], 100.0, places=2)
        self.assertLess(gpu_cov["shared_valid_pct"], 85.0)
        self.assertEqual(res["cpu_validation"]["verdict"], "CROSS_VALIDATED_ON_TESTED_CYBERPUNK_LOAD")
        self.assertEqual(res["gpu_validation"]["verdict"], "INVALIDATED_UNEQUAL_OR_INSUFFICIENT_COVERAGE")

    def test_missing_and_duplicated_intervals_rejected(self):
        base = datetime(2026, 11, 30, 14, 15, 0, tzinfo=timezone.utc)
        od_lines, pm_chunks = _make_aligned_stream_pair(
            n_samples=20, start_dt=base, omit_od_indices={5}, duplicate_od_index=7
        )
        bench_ctx = {
            "complete_verified": True,
            "benchmark_duration_s": 12.0,
            "temporal_attribution_valid": True,
            "benchmark_window_utc": (base.timestamp() + 5.0, base.timestamp() + 17.0),
        }
        res = self._run_analysis(od_lines, pm_chunks, bench_ctx)
        self.assertEqual(res["stream_integrity"]["od_stream"]["missing_index_gaps"], 1)
        self.assertEqual(res["stream_integrity"]["od_stream"]["duplicate_sample_indices"], 1)
        self.assertEqual(res["cpu_validation"]["verdict"], "INVALIDATED_STREAM_INTERVAL_INTEGRITY")
        self.assertEqual(res["gpu_validation"]["verdict"], "INVALIDATED_STREAM_INTERVAL_INTEGRITY")

    def test_overlapping_intervals_gt_10ms_rejected(self):
        base = datetime(2026, 11, 30, 14, 15, 0, tzinfo=timezone.utc)
        od_lines, pm_chunks = _make_aligned_stream_pair(n_samples=20, start_dt=base)
        # Inject an overlapping 1.0s interval shifted 0.4s backward inside OVERDRIVE
        doc = json.loads(od_lines[10])
        t_back = datetime.fromisoformat(doc["wall_time_utc"].replace("Z", "+00:00")) - timedelta(seconds=0.4)
        doc["wall_time_utc"] = t_back.strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"
        od_lines[10] = json.dumps(doc)
        bench_ctx = {
            "complete_verified": True,
            "benchmark_duration_s": 12.0,
            "temporal_attribution_valid": True,
            "benchmark_window_utc": (base.timestamp() + 5.0, base.timestamp() + 17.0),
        }
        res = self._run_analysis(od_lines, pm_chunks, bench_ctx)
        self.assertGreater(res["stream_integrity"]["od_stream"]["self_overlapping_intervals"], 0)
        self.assertEqual(res["cpu_validation"]["verdict"], "INVALIDATED_STREAM_INTERVAL_INTEGRITY")
        self.assertEqual(res["gpu_validation"]["verdict"], "INVALIDATED_STREAM_INTERVAL_INTEGRITY")

    def test_invalid_timestamp_anchor_intersection_rejected(self):
        base = datetime(2026, 11, 30, 14, 15, 0, tzinfo=timezone.utc)
        od_lines, pm_chunks = _make_aligned_stream_pair(
            n_samples=20, start_dt=base, corrupt_pm_last_date=True
        )
        bench_ctx = {
            "complete_verified": True,
            "benchmark_duration_s": 12.0,
            "temporal_attribution_valid": True,
            "benchmark_window_utc": (base.timestamp() + 5.0, base.timestamp() + 17.0),
        }
        res = self._run_analysis(od_lines, pm_chunks, bench_ctx)
        self.assertFalse(res["powermetrics_anchor"]["floor_constraint_satisfied"])
        self.assertIsNone(res["anchor_sensitivity"])
        self.assertEqual(res["cpu_validation"]["verdict"], "INVALIDATED_TIMESTAMP_ANCHOR")
        self.assertEqual(res["gpu_validation"]["verdict"], "INVALIDATED_TIMESTAMP_ANCHOR")

    def test_cli_structured_failure_on_corrupted_benchmark_dir_without_called_process_error(self):
        import subprocess
        base = datetime(2026, 11, 30, 14, 15, 0, tzinfo=timezone.utc)
        od_lines, pm_chunks = _make_aligned_stream_pair(n_samples=20, start_dt=base)
        with tempfile.TemporaryDirectory() as tmp:
            pm_path = os.path.join(tmp, "pm.plist")
            od_path = os.path.join(tmp, "od.jsonl")
            bad_bench = os.path.join(tmp, "bad_bench")
            out_json = os.path.join(tmp, "out.json")
            os.makedirs(bad_bench)
            with open(os.path.join(bad_bench, "frames.csv"), "w") as f:
                f.write("Frame index, Frame time (ms)\n0, 20.00\n")  # Incomplete (<10 frames, no summary.json)
            with open(pm_path, "wb") as f:
                f.write(b"\x00".join(pm_chunks))
            with open(od_path, "w", encoding="utf-8") as f:
                f.write("\n".join(od_lines))

            proc = subprocess.run(
                [sys.executable, os.path.join(SCRIPTS_DIR, "analyze_e3_01.py"),
                 "--powermetrics-plist", pm_path, "--overdrive-jsonl", od_path,
                 "--benchmark-dir", bad_bench, "--out-json", out_json],
                capture_output=True, text=True
            )
            self.assertEqual(proc.returncode, 0, msg=proc.stderr)
            self.assertNotIn("CalledProcessError", proc.stderr)
            with open(out_json, "r", encoding="utf-8") as f:
                rep = json.load(f)
            self.assertEqual(rep["analysis_status"], "BENCHMARK_PARSE_FAILED")
            self.assertIsNotNone(rep["benchmark_parse_error"])
            self.assertEqual(rep["cross_validation"]["cpu_validation"]["verdict"], "INCONCLUSIVE_NO_BENCHMARK_ARTIFACT")
            self.assertFalse(rep["efficiency_metrics"]["computed"])

    def test_efficiency_estimate_classification_on_real_r2(self):
        r2_analysis = os.path.join(os.path.dirname(SCRIPTS_DIR), "experiments", "E3-01", "trials", "E3-01_active_3d_r2", "e3_01_analysis.json")
        if os.path.isfile(r2_analysis):
            with open(r2_analysis, "r", encoding="utf-8") as f:
                rep = json.load(f)
            if rep.get("benchmark_context", {}).get("window_source") == "estimated_from_file_mtime":
                self.assertTrue(rep["benchmark_context"]["window_is_estimate"])
                self.assertTrue(rep["efficiency_metrics"]["is_estimate"])
                self.assertEqual(rep["efficiency_metrics"]["estimate_classification"], "estimated_from_file_mtime_window")


if __name__ == "__main__":
    unittest.main(verbosity=2)
