#!/usr/bin/env python3
import json
import math
import os
import sys
import tempfile
import unittest

HARNESS_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, HARNESS_DIR)

import overdrive_experiment as ox


class ExperimentHarnessTests(unittest.TestCase):
    def test_state_machine_transitions(self):
        t = ox.TrialRecord(
            trial_id="E3-01_baseline_r1",
            experiment_id="E3-01",
            condition_label="baseline",
            replicate_index=1,
        )
        self.assertEqual(t.state, ox.TrialState.REGISTERED)
        with self.assertRaises(ValueError):
            t.transition(ox.TrialState.COMPLETE, "illegal skip")

        t.transition(ox.TrialState.AWAITING_APPROVAL, "awaiting user approval")
        t.transition(ox.TrialState.PREFLIGHT, "approved")
        t.transition(ox.TrialState.READY, "preflight clean")
        t.transition(ox.TrialState.COLLECTING, "benchmark started")
        t.transition(ox.TrialState.VALIDATING, "benchmark finished")
        t.transition(ox.TrialState.COOLDOWN, "cooldown start")
        t.transition(ox.TrialState.COMPLETE, "cooldown clean")
        self.assertEqual(t.state, ox.TrialState.COMPLETE)
        self.assertEqual(len(t.state_history), 8)

    def test_artifact_discovery_and_preservation(self):
        with tempfile.TemporaryDirectory() as tmp:
            bench_root = os.path.join(tmp, "benchmarkResults")
            os.makedirs(os.path.join(bench_root, "benchmark_old"))
            before = ox.list_benchmark_dirs(bench_root)
            self.assertEqual(before, {"benchmark_old"})

            # No new directory -> raises
            with self.assertRaises(RuntimeError):
                ox.discover_new_benchmark_dir(before, bench_root)

            new_dir = os.path.join(bench_root, "benchmark_new")
            os.makedirs(new_dir)
            with open(os.path.join(new_dir, "frames.csv"), "w") as f:
                f.write("Frame index, Frame time (ms)\n0, 20.00\n")
            with open(os.path.join(new_dir, "summary.json"), "w") as f:
                f.write("{}")
            cfg = os.path.join(tmp, "UserSettings.json")
            with open(cfg, "w") as f:
                f.write('{"version":140,"data":[]}')

            discovered = ox.discover_new_benchmark_dir(before, bench_root)
            self.assertEqual(discovered, new_dir)

            raw_dir = os.path.join(tmp, "trial_raw")
            preserved = ox.preserve_raw_artifacts(raw_dir, benchmark_dir=discovered, usersettings_path=cfg)
            self.assertIn("frames_csv", preserved)
            self.assertIn("summary_json", preserved)
            self.assertIn("usersettings_json", preserved)
            self.assertEqual(len(preserved["frames_csv"]["sha256"]), 64)

            # Symlink rejection
            sym = os.path.join(tmp, "evil_link.json")
            os.symlink(cfg, sym)
            with self.assertRaises(ValueError):
                ox.capture_cyberpunk_config_snapshot(sym)

    def test_existing_trial_directory_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            r1 = ox.prepare_isolated_trial_dir(tmp, "E3-01", "E3-01_active_3d_r1")
            self.assertTrue(os.path.isdir(os.path.join(r1, "raw")))
            with self.assertRaises(FileExistsError):
                ox.prepare_isolated_trial_dir(tmp, "E3-01", "E3-01_active_3d_r1")
            r2 = ox.prepare_isolated_trial_dir(tmp, "E3-01", "E3-01_active_3d_r2")
            self.assertNotEqual(r1, r2)

    def test_existing_benchmark_directory_updated_artifacts_discovered(self):
        with tempfile.TemporaryDirectory() as tmp:
            bench_root = os.path.join(tmp, "benchmarkResults")
            existing = os.path.join(bench_root, "benchmark_existing")
            os.makedirs(existing)
            with open(os.path.join(existing, "frames.csv"), "w") as f:
                f.write("Frame index, Frame time (ms)\n0, 20.00\n")
            with open(os.path.join(existing, "summary.json"), "w") as f:
                f.write('{"v":1}')

            before_inv = ox.snapshot_benchmark_inventory(bench_root)
            # Modify existing directory's summary.json & frames.csv in place
            with open(os.path.join(existing, "frames.csv"), "w") as f:
                f.write("Frame index, Frame time (ms)\n0, 16.00\n1, 16.00\n")
            with open(os.path.join(existing, "summary.json"), "w") as f:
                f.write('{"v":2}')

            res = ox.discover_updated_benchmark_dir(before_inv, bench_root, stabilize_timeout_s=0.3, poll_interval_s=0.05)
            self.assertEqual(res["directory_name"], "benchmark_existing")
            self.assertEqual(res["discovery_kind"], "existing_directory_updated_artifacts")

    def test_collector_readiness_timeout_and_early_exit(self):
        with tempfile.TemporaryDirectory() as tmp:
            od_p = os.path.join(tmp, "od.jsonl")
            pm_p = os.path.join(tmp, "pm.plist")
            with open(od_p, "w") as f:
                f.write('{"sample_index":0,"wall_time_utc":"2026-11-30T14:00:00Z"}\n')
            with open(pm_p, "wb") as f:
                f.write(b"<?xml version='1.0'?><plist><dict>")  # Missing closing </plist>

            with self.assertRaises(RuntimeError) as ctx:
                ox.verify_collectors_readiness(od_p, pm_p, lambda: True, lambda: True, timeout_s=0.15, poll_interval_s=0.04)
            self.assertIn("collector_readiness_timeout", str(ctx.exception))

            # Early dead collector check
            with self.assertRaises(RuntimeError) as ctx2:
                ox.verify_collectors_readiness(od_p, pm_p, lambda: True, lambda: False, timeout_s=0.5, poll_interval_s=0.04)
            self.assertIn("collector_readiness_failed", str(ctx2.exception))

            # Complete plist succeeds cleanly
            with open(pm_p, "wb") as f:
                f.write(b"<?xml version='1.0'?><plist><dict/></plist>\x00")
            meta = ox.verify_collectors_readiness(od_p, pm_p, lambda: True, lambda: True, timeout_s=0.5, poll_interval_s=0.04)
            self.assertTrue(meta["ready"])

    def test_direct_vs_trapezoidal_methodology_guard(self):
        direct = ox.direct_interval_energy_joules([(1.0, 10.0), (2.0, 20.0)])
        self.assertAlmostEqual(direct["total_joules"], 50.0, places=9)
        with self.assertRaises(ValueError):
            ox.trapezoidal_energy_joules([(0.0, 10.0), (1.0, 20.0)], is_instantaneous_samples=False)

    def test_missing_or_non_executable_cli_binary_returns_structured_error(self):
        with tempfile.TemporaryDirectory() as tmp:
            missing = ox.run_overdrive_cli(["--version"], repo_root=tmp)
            self.assertFalse(missing["ok"])
            self.assertEqual(missing["error_type"], "missing_cli_binary")

            non_exec = os.path.join(tmp, "fake_overdrive")
            with open(non_exec, "w") as f:
                f.write("#!/bin/sh\nexit 0\n")
            os.chmod(non_exec, 0o644)
            bad = ox.run_overdrive_cli(["--version"], repo_root=tmp, cli_bin=non_exec)
            self.assertFalse(bad["ok"])
            self.assertEqual(bad["error_type"], "non_executable_cli_binary")

            pf = ox.run_preflight(tmp, cli_bin=non_exec)
            self.assertFalse(pf["ok"])
            self.assertEqual(pf["error_type"], "non_executable_cli_binary")

    def test_campaign_analyzer_variation_cv_and_invalid_trial_preservation(self):
        sys.path.insert(0, os.path.join(os.path.dirname(HARNESS_DIR), "scripts"))
        import analyze_campaign as ac

        with tempfile.TemporaryDirectory() as tmp:
            trials = os.path.join(tmp, "E3-02", "trials")
            for idx, (rfps, pfps, p99, low1) in enumerate([(47.5, 95.0, 26.0, 36.0), (48.0, 96.0, 25.5, 36.5), (47.0, 94.0, 26.5, 35.5)], 1):
                td = os.path.join(trials, f"E3-02_baseline_r{idx}")
                os.makedirs(td)
                with open(os.path.join(td, "trial_record.json"), "w") as f:
                    json.dump({"trial_id": f"E3-02_baseline_r{idx}", "state": "COMPLETE"}, f)
                with open(os.path.join(td, "trial_analysis.json"), "w") as f:
                    json.dump({
                        "config_status": {"pre_canonical_sha256": "abc", "config_immutable": True},
                        "telemetry_sync": {"pid_changed_during_window": False, "thermal_states_during": ["nominal"], "missed_deadlines_during": 0},
                        "benchmark_parse": {
                            "completeness_status": "complete_verified",
                            "frame_stats": {
                                "recorded_frame_count": 3000, "rendered_frame_count": 3000, "generated_frame_count": 3000,
                                "presentation_frame_count": 6000, "frame_generation_status": "fsr3_enabled_2x",
                                "total_duration_s": 63.0, "rendered_avg_fps": rfps, "presentation_avg_fps": pfps,
                                "one_pct_low_fps_slowest_1pct_mean": low1, "one_pct_low_fps_reciprocal_p99": low1 + 1.0,
                                "median_frame_time_ms": 21.0, "p95_frame_time_ms": 24.0, "p99_frame_time_ms": p99,
                                "population_stddev_ms": 2.0, "frames_above_2x_median_count": 0,
                            },
                            "summary_metadata": {"game_reported_average_fps": pfps, "game_reported_min_fps": pfps - 10, "game_reported_max_fps": pfps + 10},
                        },
                    }, f)

            # Preserved invalidated trial must be listed under excluded_trials, not discarded
            bad_td = os.path.join(trials, "E3-02_baseline_r4_invalid")
            os.makedirs(bad_td)
            with open(os.path.join(bad_td, "trial_record.json"), "w") as f:
                json.dump({"trial_id": "E3-02_baseline_r4_invalid", "state": "INVALIDATED", "invalidation_reason": "config_mutated"}, f)

            camp = ac.analyze_campaign("E3-02", tmp)
            self.assertEqual(camp["valid_trial_count"], 3)
            self.assertEqual(camp["excluded_trial_count"], 1)
            self.assertEqual(camp["excluded_trials"][0]["exclusion_reason"], "config_mutated")
            self.assertAlmostEqual(camp["aggregate_metrics"]["rendered_avg_fps"]["mean"], 47.5, places=6)
            self.assertIsNotNone(camp["practical_noise_floor"]["rendered_avg_fps_cv_pct"])

    def test_config_snapshot_and_diff(self):
        with tempfile.TemporaryDirectory() as tmp:
            p1 = os.path.join(tmp, "u1.json")
            p2 = os.path.join(tmp, "u2.json")
            d1 = {
                "version": 140,
                "data": [
                    {"group_name": "/audio/volume", "options": [{"name": "MasterVolume", "type": "int", "value": 100}]},
                    {"group_name": "/video/display", "options": [{"name": "Resolution", "type": "string_list", "value": "1800x1125", "index": 3}]},
                    {"group_name": "/graphics/advanced", "options": [{"name": "GlobaIlluminationRange", "type": "string_list", "value": "High", "index": 0}]},
                ],
            }
            d2 = json.loads(json.dumps(d1))
            d2["data"][0]["options"][0]["value"] = 20  # Audio change only -> canonical rendering hash must match
            with open(p1, "w") as f:
                json.dump(d1, f)
            with open(p2, "w") as f:
                json.dump(d2, f)

            s1 = ox.capture_cyberpunk_config_snapshot(p1)
            s2 = ox.capture_cyberpunk_config_snapshot(p2)
            self.assertEqual(s1["canonical_settings_sha256"], s2["canonical_settings_sha256"])
            self.assertNotEqual(s1["full_canonical_sha256"], s2["full_canonical_sha256"])
            self.assertEqual(ox.diff_config_snapshots(s1, s2), [])

            d2["data"][2]["options"][0]["value"] = "Low"
            with open(p2, "w") as f:
                json.dump(d2, f)
            s3 = ox.capture_cyberpunk_config_snapshot(p2)
            self.assertNotEqual(s1["canonical_settings_sha256"], s3["canonical_settings_sha256"])
            diffs = ox.diff_config_snapshots(s1, s3)
            self.assertEqual(len(diffs), 1)
            self.assertEqual(diffs[0]["option_name"], "GlobaIlluminationRange")

    def test_boundary_synchronization_and_energy_integration(self):
        # Verify production Swift JSONL schema ('nominal', 'fair', 'serious', 'critical',
        # 'memory.pressure.level', 'power.low_power_mode') AND numeric backward-compatibility.
        self.assertEqual(ox.normalize_thermal_state("nominal"), "nominal")
        self.assertEqual(ox.normalize_thermal_state("FAIR"), "fair")
        self.assertEqual(ox.normalize_thermal_state("serious"), "serious")
        self.assertEqual(ox.normalize_thermal_state("critical"), "critical")
        self.assertEqual(ox.normalize_thermal_state(0), "nominal")
        self.assertEqual(ox.normalize_thermal_state(3), "critical")
        self.assertIsNone(ox.normalize_thermal_state(True))
        self.assertTrue(ox.is_elevated_thermal_state("serious"))
        self.assertTrue(ox.is_elevated_thermal_state("critical"))
        self.assertFalse(ox.is_elevated_thermal_state("nominal"))
        self.assertFalse(ox.is_elevated_thermal_state("fair"))

        samples = [
            {
                "sample_index": 0,
                "monotonic_timestamp_ns": 900_000_000,
                "wall_time_utc": "2026-11-30T15:28:33.290Z",
                "missed_deadline": False,
                "target_process": {"pid": 42, "executable_name": "Cyberpunk2077", "start_time_sec": 10, "start_time_usec": 5},
                "metrics": [
                    {"metric": "cpu.utilization.system", "availability": "insufficient_samples", "value": None},
                    {"metric": "memory.pressure.level", "availability": "available", "value": "warn"},
                    {"metric": "thermal.state", "availability": "available", "value": "nominal"},
                    {"metric": "power.low_power_mode", "availability": "available", "value": False},
                ],
            },
            {
                "sample_index": 1,
                "monotonic_timestamp_ns": 1_000_000_000,
                "wall_time_utc": "2026-11-30T15:28:34.290Z",
                "missed_deadline": False,
                "target_process": {"pid": 42, "executable_name": "Cyberpunk2077", "start_time_sec": 10, "start_time_usec": 5},
                "metrics": [
                    {"metric": "cpu.utilization.system", "availability": "available", "value": 42.5},
                    {"metric": "memory.pressure.level", "availability": "available", "value": "warn"},
                    {"metric": "thermal.state", "availability": "available", "value": "nominal"},
                    {"metric": "power.low_power_mode", "availability": "available", "value": False},
                ],
            },
            {
                "sample_index": 2,
                "monotonic_timestamp_ns": 2_000_000_000,
                "wall_time_utc": "2026-11-30T15:28:35.290Z",
                "missed_deadline": True,
                "target_process": {"pid": 42, "executable_name": "Cyberpunk2077", "start_time_sec": 10, "start_time_usec": 5},
                "metrics": [
                    {"metric": "memory.pressure.level", "availability": "available", "value": "critical"},
                    {"metric": "thermal.state", "availability": "available", "value": "fair"},
                    {"metric": "power.low_power_mode", "availability": "available", "value": False},
                ],
            },
            {
                "sample_index": 3,
                "monotonic_timestamp_ns": 3_000_000_000,
                "wall_time_utc": "2026-11-30T15:28:36.290Z",
                "missed_deadline": False,
                "target_process": {"pid": 42, "executable_name": "Cyberpunk2077", "start_time_sec": 10, "start_time_usec": 5},
                "metrics": [
                    {"metric": "thermal.state", "availability": "available", "value": "fair"},
                    {"metric": "power.low_power_mode", "availability": "available", "value": False},
                ],
            },
            {
                "sample_index": 4,
                "monotonic_timestamp_ns": 3_500_000_000,
                "wall_time_utc": "2026-11-30T15:28:36.790Z",
                "missed_deadline": False,
                "target_process": {"pid": 42, "executable_name": "Cyberpunk2077", "start_time_sec": 10, "start_time_usec": 5},
                "metrics": [
                    {"metric": "thermal.state", "availability": "available", "value": "nominal"},
                ],
            },
        ]
        aligned = ox.align_telemetry_to_window(samples, 1_000_000_000, 3_000_000_000, expected_pid=42)
        self.assertEqual(aligned["pre_count"], 1)
        self.assertEqual(aligned["during_count"], 3)
        self.assertEqual(aligned["post_count"], 1)
        self.assertEqual(aligned["missed_deadlines_during"], 1)
        self.assertEqual(aligned["thermal_states_during"], ["nominal", "fair"])
        self.assertEqual(aligned["memory_pressure_levels_during"], ["critical", "warn"])
        self.assertEqual(aligned["low_power_mode_during"], [False])
        self.assertFalse(aligned["pid_changed_during_window"])

        # Trapezoidal integration on irregular grid:
        # [0, 1]: avg(10, 20)*1 = 15 J
        # [1, 3]: avg(20, 30)*2 = 50 J -> Total = 65 J over 3s -> mean = 21.6667 W
        res = ox.trapezoidal_energy_joules([(0.0, 10.0), (1.0, 20.0), (3.0, 30.0)])
        self.assertAlmostEqual(res["total_joules"], 65.0, places=9)
        self.assertAlmostEqual(res["duration_s"], 3.0, places=9)
        self.assertAlmostEqual(res["mean_power_w"], 65.0 / 3.0, places=9)

        # Uncalibrated guard must refuse energy_per_frame
        epf_uncal = ox.compute_energy_per_frame(65.0, 130, is_power_calibrated=False, config_valid=True)
        self.assertIsNone(epf_uncal["energy_per_frame_joules"])
        self.assertFalse(epf_uncal["valid"])

        epf_cal = ox.compute_energy_per_frame(65.0, 130, is_power_calibrated=True, config_valid=True)
        self.assertTrue(epf_cal["valid"])
        self.assertAlmostEqual(epf_cal["energy_per_frame_joules"], 0.5, places=9)

    def test_real_recorded_swift_jsonl_alignment_and_workflow_resume_resilience(self):
        scripts_dir = os.path.join(os.path.dirname(HARNESS_DIR), "scripts")
        if scripts_dir not in sys.path:
            sys.path.insert(0, scripts_dir)
        import run_benchmark_workflow as rbw
        import analyze_campaign as ac

        # Verify against actual recorded Swift telemetry schema in repo when present
        phase3_root = os.path.dirname(HARNESS_DIR)
        real_jsonl_candidates = [
            os.path.join(phase3_root, "experiments", "E3-02", "trials", "E3-02_baseline_locked_1hz_r1", "raw", "overdrive_telemetry.jsonl"),
            os.path.join(phase3_root, "experiments", "E3-01", "trials", "E3-01_active_3d_r2", "raw", "overdrive_telemetry.jsonl"),
        ]
        for jp in real_jsonl_candidates:
            if os.path.isfile(jp):
                with open(jp, encoding="utf-8") as f:
                    real_samples = [json.loads(line) for line in f if line.strip()]
                self.assertGreater(len(real_samples), 10)
                t0 = int(real_samples[1]["monotonic_timestamp_ns"])
                t1 = int(real_samples[-2]["monotonic_timestamp_ns"])
                pid = (real_samples[1].get("target_process") or {}).get("pid")
                aligned_real = ox.align_telemetry_to_window(real_samples, t0, t1, expected_pid=pid)
                self.assertGreater(aligned_real["during_count"], 5)
                self.assertFalse(aligned_real["pid_changed_during_window"])
                self.assertEqual(aligned_real["thermal_states_during"], ["nominal"])

        # Test crash-safe post-processing preservation + resume skip/attempt slot allocation
        with tempfile.TemporaryDirectory() as tmp:
            exp_id = "E3-99"
            trials_dir = os.path.join(tmp, exp_id, "trials")

            # 1) Trial stuck in VALIDATING raises exception -> _record_postprocess_exception preserves ABORTED + summary
            t1_dir = ox.prepare_isolated_trial_dir(tmp, exp_id, "E3-99_base_r1")
            rec1_path = os.path.join(t1_dir, "trial_record.json")
            rec1 = ox.TrialRecord(trial_id="E3-99_base_r1", experiment_id=exp_id, condition_label="base", replicate_index=1)
            rec1.transition(ox.TrialState.PREFLIGHT, "p")
            rec1.transition(ox.TrialState.READY, "r")
            rec1.transition(ox.TrialState.COLLECTING, "c")
            rec1.transition(ox.TrialState.VALIDATING, "v")
            try:
                raise ValueError("simulated_postprocess_boom")
            except Exception as exc:
                err_res = rbw._record_postprocess_exception(trial_dir=t1_dir, rec=rec1, rec_path=rec1_path, exc=exc)
            self.assertTrue(err_res["postprocess_exception"])
            self.assertEqual(err_res["state"], "ABORTED")
            self.assertTrue(os.path.isfile(os.path.join(t1_dir, "postprocess_error.json")))
            summary = ac.analyze_campaign(exp_id, tmp)
            self.assertEqual(summary["excluded_trial_count"], 1)
            self.assertIn("postprocess_exception:ValueError", summary["excluded_trials"][0]["exclusion_reason"])

            # 2) Resume allocates attempt2 for failed r1 without overwriting r1
            slot1, skipped1 = rbw._resolve_resume_trial_slot(tmp, exp_id, "E3-99_base_r1", "sha_abc")
            self.assertEqual(slot1, "E3-99_base_r1_attempt2")
            self.assertIsNone(skipped1)

            # 3) Verified COMPLETE r2 is skipped by --resume
            t2_dir = ox.prepare_isolated_trial_dir(tmp, exp_id, "E3-99_base_r2")
            rec2 = ox.TrialRecord(trial_id="E3-99_base_r2", experiment_id=exp_id, condition_label="base", replicate_index=2, state=ox.TrialState.COMPLETE)
            with open(os.path.join(t2_dir, "trial_record.json"), "w") as f:
                json.dump(rec2.to_dict(), f)
            with open(os.path.join(t2_dir, "trial_analysis.json"), "w") as f:
                json.dump({
                    "config_status": {"pre_canonical_sha256": "sha_abc", "config_immutable": True},
                    "telemetry_sync": {"pid_changed_during_window": False},
                    "benchmark_parse": {"completeness_status": "complete_verified"},
                    "telemetry_invalidated": False,
                }, f)
            slot2, skipped2 = rbw._resolve_resume_trial_slot(tmp, exp_id, "E3-99_base_r2", "sha_abc")
            self.assertIsNone(slot2)
            self.assertEqual(skipped2, "E3-99_base_r2")

            # 4) Recover synthetic VALIDATING trial from preserved raw/ without touching raw/
            t3_dir = ox.prepare_isolated_trial_dir(tmp, exp_id, "E3-99_base_r3")
            t3_raw = os.path.join(t3_dir, "raw")
            os.makedirs(os.path.join(t3_raw, "benchmark_artifact"))
            cfg_obj = {"version": 140, "data": [{"group_name": "/video/display", "options": [{"name": "Resolution", "type": "string_list", "value": "1800x1125", "index": 0}]}]}
            for fname in ("UserSettings.pre.json", "UserSettings.post.json"):
                with open(os.path.join(t3_raw, fname), "w") as f:
                    json.dump(cfg_obj, f)
            with open(os.path.join(t3_raw, "benchmark_artifact", "frames.csv"), "w") as f:
                f.write("Frame index, Frame time (ms)\n0, 20.00\n")
            with open(os.path.join(t3_raw, "benchmark_artifact", "summary.json"), "w") as f:
                json.dump({"RootType": "worldBenchmarkSummary", "Data": {"time": 0.02, "frameNumber": 1}}, f)
            with open(os.path.join(t3_raw, "readiness_timestamps.json"), "w") as f:
                json.dump({"ready": True, "ready_utc": "2026-11-30T15:00:00Z"}, f)
            # Telemetry covering the last 60s ending after frames.csv mtime
            now_epoch = os.stat(os.path.join(t3_raw, "benchmark_artifact", "frames.csv")).st_mtime + 1.0
            t3_samples = []
            for idx in range(5):
                wall_iso = ox.datetime.fromtimestamp(now_epoch - (4 - idx), tz=ox.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ")
                t3_samples.append({
                    "sample_index": idx,
                    "monotonic_timestamp_ns": 1_000_000_000_000 + idx * 1_000_000_000,
                    "wall_time_utc": wall_iso,
                    "missed_deadline": False,
                    "target_process": {"pid": 777, "start_time_sec": 100, "start_time_usec": 200},
                    "metrics": [
                        {"metric": "thermal.state", "availability": "available", "value": "nominal"},
                        {"metric": "memory.pressure.level", "availability": "available", "value": "normal"},
                        {"metric": "power.low_power_mode", "availability": "available", "value": False},
                    ],
                })
            jsonl_path = os.path.join(t3_raw, "overdrive_telemetry.jsonl")
            with open(jsonl_path, "w") as f:
                for row in t3_samples:
                    f.write(json.dumps(row) + "\n")
            before_jsonl_hash = ox.sha256_file(jsonl_path)

            rec3 = ox.TrialRecord(
                trial_id="E3-99_base_r3",
                experiment_id=exp_id,
                condition_label="base",
                replicate_index=3,
                preflight_report={"games_detection": [{"game_id": "cyberpunk2077", "status": "running", "pid": 777}]},
            )
            rec3.transition(ox.TrialState.PREFLIGHT, "p")
            rec3.transition(ox.TrialState.READY, "r")
            rec3.transition(ox.TrialState.COLLECTING, "c")
            rec3.transition(ox.TrialState.VALIDATING, "v")
            with open(os.path.join(t3_dir, "trial_record.json"), "w") as f:
                json.dump(rec3.to_dict(), f)

            fake_cli = os.path.join(tmp, "fake_cli.sh")
            with open(fake_cli, "w") as f:
                f.write(
                    '#!/bin/sh\n'
                    'cat <<EOF\n'
                    '{"completeness_status":"complete_verified","frame_stats":{"recorded_frame_count":3000,"rendered_frame_count":3000,"generated_frame_count":3000,"presentation_frame_count":6000,"frame_generation_status":"fsr3_enabled_2x","total_duration_s":2.0,"rendered_avg_fps":47.5,"presentation_avg_fps":95.0,"one_pct_low_fps_slowest_1pct_mean":37.0,"one_pct_low_fps_reciprocal_p99":38.0,"median_frame_time_ms":21.0,"p95_frame_time_ms":24.0,"p99_frame_time_ms":26.0,"population_stddev_ms":2.0,"frames_above_2x_median_count":0},"summary_metadata":{"game_reported_average_fps":95.0,"game_reported_min_fps":82.0,"game_reported_max_fps":110.0}}\n'
                    'EOF\n'
                )
            os.chmod(fake_cli, 0o755)

            rec_out = rbw.recover_existing_trial(
                experiment_id=exp_id,
                trial_id="E3-99_base_r3",
                experiments_root=tmp,
                repo_root=tmp,
                cli_bin=fake_cli,
            )
            self.assertTrue(rec_out["recovered"])
            self.assertEqual(rec_out["state"], "COMPLETE")
            self.assertEqual(ox.sha256_file(jsonl_path), before_jsonl_hash)
            with open(os.path.join(t3_dir, "trial_analysis.json")) as f:
                t3_an = json.load(f)
            self.assertEqual(t3_an["telemetry_sync"]["thermal_states_during"], ["nominal"])
            self.assertFalse(t3_an["telemetry_invalidated"])

            # 5) Resume slot planning + no post-final-trial cooldown
            pending, skipped = rbw.plan_pending_trial_slots(
                experiments_root=tmp,
                experiment_id=exp_id,
                condition_label="base",
                runs=3,
                start_replicate=1,
                expected_config_sha256="sha_abc",
                resume=True,
            )
            # r2 was COMPLETE+verified (sha_abc), r1 aborted (needs _attempt2), r3 was COMPLETE with mismatching sha?
            # Actually t3_dir had resolution config hash != "sha_abc", so pending has (1, r1_attempt2) and (3, r3_attempt2)
            self.assertEqual(skipped, [(2, "E3-99_base_r2")])
            self.assertEqual(pending, [(1, "E3-99_base_r1_attempt2"), (3, "E3-99_base_r3_attempt2")])
            self.assertEqual(rbw.effective_cooldown_for_slot(0, len(pending), 120), 120)
            self.assertEqual(rbw.effective_cooldown_for_slot(1, len(pending), 120), 0)
            self.assertEqual(rbw.effective_cooldown_for_slot(0, 1, 120), 0)

            # 6) _summarize_window_power & analyze_campaign optional power metric aggregation
            pwr_samples = [
                {
                    "metrics": [
                        {"metric": "power.cpu.experimental", "availability": "experimental", "interval_s": 1.0, "value": 6.0},
                        {"metric": "power.gpu.experimental", "availability": "experimental", "interval_s": 1.0, "value": 14.0},
                    ]
                },
                {
                    "metrics": [
                        {"metric": "power.cpu.experimental", "availability": "experimental", "interval_s": 1.0, "value": 8.0},
                        {"metric": "power.gpu.experimental", "availability": "experimental", "interval_s": 1.0, "value": 16.0},
                    ]
                },
            ]
            ps = rbw._summarize_window_power(pwr_samples, {"frame_stats": {"rendered_frame_count": 100, "presentation_frame_count": 200}})
            self.assertIsNotNone(ps)
            self.assertTrue(ps["is_estimate"])
            self.assertAlmostEqual(ps["cpu_mean_w"], 7.0, places=9)
            self.assertAlmostEqual(ps["gpu_mean_w"], 15.0, places=9)
            self.assertAlmostEqual(ps["combined_cpu_gpu_mean_w"], 22.0, places=9)
            self.assertAlmostEqual(ps["cpu_gpu_total_joules_estimate"], 44.0, places=9)
            self.assertAlmostEqual(ps["cpu_gpu_j_per_rendered_frame_estimate"], 0.44, places=9)
            self.assertAlmostEqual(ps["cpu_gpu_j_per_presented_frame_estimate"], 0.22, places=9)

            # 7) E3-06 2-run pilot analyzer: FPS limiter scope classification + single-factor check
            import analyze_e3_06_pilot as p06
            lim_pres = p06.classify_fps_limiter_behavior(
                fps_clamp=60,
                maximum_fps_on_off=True,
                rendered_avg_fps=30.1,
                presentation_avg_fps=60.1,
                frame_generation_status="fsr3_enabled_2x",
            )
            self.assertTrue(lim_pres["limiter_enabled_in_config"])
            self.assertEqual(lim_pres["inferred_limiter_scope"], "caps_presented_frames")

            lim_rend = p06.classify_fps_limiter_behavior(
                fps_clamp=60,
                maximum_fps_on_off=True,
                rendered_avg_fps=59.9,
                presentation_avg_fps=119.8,
                frame_generation_status="fsr3_enabled_2x",
            )
            self.assertEqual(lim_rend["inferred_limiter_scope"], "caps_rendered_frames")

            # Peak-ceiling rendered FPS clamp detection (even when avg rendered FPS < 60)
            lim_peak = p06.classify_fps_limiter_behavior(
                fps_clamp=60,
                maximum_fps_on_off=True,
                rendered_avg_fps=47.01,
                presentation_avg_fps=94.02,
                frame_generation_status="fsr3_enabled_2x",
                max_inst_rendered_fps=60.06,
            )
            self.assertEqual(lim_peak["inferred_limiter_scope"], "caps_rendered_frames")

            # 8) Bounded EINTR retry handling + cancellation escape
            ox.reset_cancel()
            attempts = {"n": 0}
            def flaky_once():
                attempts["n"] += 1
                if attempts["n"] < 3:
                    raise InterruptedError(4, "Interrupted system call")
                return ["benchmark_a"]
            self.assertEqual(ox.run_with_eintr_retry(flaky_once, max_retries=3, retry_delay_s=0.0), ["benchmark_a"])
            self.assertEqual(attempts["n"], 3)

            # Exhausted bounded retries raise InterruptedError cleanly
            def always_eintr():
                raise InterruptedError(4, "Interrupted system call")
            with self.assertRaises(InterruptedError):
                ox.run_with_eintr_retry(always_eintr, max_retries=2, retry_delay_s=0.0)

            # Cooperative cancellation aborts immediately without retrying
            cancel_calls = {"n": 0}
            def cancelled_run():
                cancel_calls["n"] += 1
                ox.request_cancel()
                raise InterruptedError(4, "Cancelled mid-call")
            try:
                with self.assertRaises(InterruptedError):
                    ox.run_with_eintr_retry(cancelled_run, max_retries=3, retry_delay_s=0.0)
                self.assertEqual(cancel_calls["n"], 1)
            finally:
                ox.reset_cancel()

    def test_statistics_fdr_bootstrap_and_pareto(self):
        b = [40.0, 41.0, 39.5, 40.5, 40.2]
        c = [48.0, 49.0, 47.5, 48.5, 48.2]
        mw = ox.mann_whitney_u(c, b)
        self.assertFalse(mw["underpowered"])
        self.assertAlmostEqual(mw["rank_biserial_r"], 1.0, places=9)
        self.assertLess(mw["p_value_two_sided"], 0.02)

        boot = ox.bootstrap_median_diff_ci(b, c, n_resamples=1000, seed=7)
        self.assertAlmostEqual(boot["observed_median_diff"], 8.0, places=6)
        self.assertGreater(boot["diff_ci_low"], 6.0)
        self.assertLess(boot["diff_ci_high"], 10.0)

        q = ox.benjamini_hochberg_fdr([0.001, 0.04, 0.03, 0.5])
        self.assertEqual(len(q), 4)
        self.assertAlmostEqual(q[0], 0.004, places=9)
        self.assertAlmostEqual(q[2], 0.0533333333, places=6)
        self.assertAlmostEqual(q[1], 0.0533333333, places=6)
        self.assertAlmostEqual(q[3], 0.5, places=9)

        configs = [
            {"id": "A", "avg_fps": 60.0, "one_pct_low": 45.0, "watts": 25.0},
            {"id": "B", "avg_fps": 50.0, "one_pct_low": 40.0, "watts": 30.0},  # strictly dominated by A
            {"id": "C", "avg_fps": 45.0, "one_pct_low": 38.0, "watts": 15.0},  # non-dominated (much lower watts)
        ]
        frontier = ox.pareto_frontier(configs, [("avg_fps", "max"), ("one_pct_low", "max"), ("watts", "min")])
        self.assertEqual([x["id"] for x in frontier], ["A", "C"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
