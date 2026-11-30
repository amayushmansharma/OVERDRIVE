#!/usr/bin/env python3
"""
OVERDRIVE Phase 3 — Reusable Non-Sudo Benchmark Trial Workflow (E3-02+).

Supports single or multi-run controlled benchmark collection with:
- Structured native CLI validation (never uncaught FileNotFoundError).
- Strict isolated trial directories (never overwrites prior trials).
- Pre/post UserSettings.json hash verification & optional expected config hash gate.
- AC power, Low Power Mode == 0, thermal.state == nominal pre-run gates.
- Default lightweight 1 Hz OVERDRIVE telemetry (no sudo, no experimental power).
- Verified collector readiness before prompting user to click 'Run Benchmark'.
- Inode/size/hash/mtime pre/post benchmark discovery + stabilization wait.
- Schema-safe parsing of Swift telemetry JSONL (including categorical thermal.state).
- Crash-safe post-processing preserving trial state & error traces on unexpected failures.
- Trial recovery from preserved raw artifacts without mutating raw evidence.
- Campaign --resume support skipping already-complete verified trials.
- Mandatory consistent cooldown + post-cooldown thermal check between runs.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import time
import traceback
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional, Tuple

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PHASE3_DIR = os.path.dirname(SCRIPT_DIR)
REPO_ROOT = os.path.dirname(PHASE3_DIR)
HARNESS_DIR = os.path.join(PHASE3_DIR, "harness")
sys.path.insert(0, HARNESS_DIR)
sys.path.insert(0, SCRIPT_DIR)

import overdrive_experiment as ox
import analyze_campaign as ac

BENCH_ROOT = os.path.expanduser(
    "~/Library/Containers/com.cdprojektred.cyberpunk/Data/Library/Application Support/CD Projekt Red/Cyberpunk 2077/benchmarkResults"
)
CFG_PATH = os.path.expanduser(
    "~/Library/Containers/com.cdprojektred.cyberpunk/Data/Library/Application Support/CD Projekt Red/Cyberpunk 2077/UserSettings.json"
)


def _atomic_write_json(path: str, payload: Any) -> None:
    tmp_path = f"{path}.tmp.{os.getpid()}"
    def _write_tmp() -> None:
        with open(tmp_path, "w", encoding="utf-8") as f:
            json.dump(payload, f, indent=2)
    ox.run_with_eintr_retry(_write_tmp)
    ox.safe_replace(tmp_path, path)


def _save_trial_record(path: str, rec: ox.TrialRecord) -> None:
    _atomic_write_json(path, rec.to_dict())


def _parse_iso_epoch(ts_str: str) -> float:
    if ts_str.endswith("Z"):
        ts_str = ts_str[:-1] + "+00:00"
    dt = datetime.fromisoformat(ts_str)
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    return dt.timestamp()


def _stop_telemetry_proc(proc: Optional[subprocess.Popen]) -> None:
    if proc is None:
        return
    if proc.poll() is None:
        proc.send_signal(signal.SIGINT)
        try:
            proc.wait(timeout=3.0)
        except subprocess.TimeoutExpired:
            proc.terminate()
            try:
                proc.wait(timeout=2.0)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()


def _verify_telemetry_ready(jsonl_path: str, proc: subprocess.Popen, timeout_s: float = 10.0) -> Dict[str, Any]:
    deadline = time.monotonic() + timeout_s
    while True:
        if proc.poll() is not None:
            raise RuntimeError(f"collector_readiness_failed: telemetry exited early (code={proc.returncode})")
        if os.path.isfile(jsonl_path):
            try:
                with open(jsonl_path, "r", encoding="utf-8") as f:
                    for line in f:
                        line = line.strip()
                        if line:
                            doc = json.loads(line)
                            if isinstance(doc, dict) and "sample_index" in doc:
                                return {"ready": True, "ready_utc": ox.utc_now_iso()}
            except (OSError, ValueError):
                pass
        if time.monotonic() >= deadline:
            raise RuntimeError(f"collector_readiness_timeout after {timeout_s:.1f}s")
        time.sleep(0.2)


def _read_latest_thermal_state(jsonl_path: str) -> Optional[str]:
    if not os.path.isfile(jsonl_path):
        return None
    try:
        with open(jsonl_path, "rb") as f:
            f.seek(0, os.SEEK_END)
            size = f.tell()
            f.seek(max(0, size - 16384), os.SEEK_SET)
            tail = f.read().decode("utf-8", errors="ignore").splitlines()
        for line in reversed(tail):
            line = line.strip()
            if not line:
                continue
            doc = json.loads(line)
            parsed = ox.extract_telemetry_sample_fields(doc)
            if parsed["thermal_state"] is not None:
                return parsed["thermal_state"]
    except Exception:
        return None
    return None


def _verify_preserved_benchmark_artifacts(
    bench_raw_dir: str,
    discovery: Optional[Dict[str, Any]],
) -> Dict[str, Dict[str, Any]]:
    """
    Verify integrity of already-preserved benchmark_artifact files (never modifies raw files).
    """
    preserved: Dict[str, Dict[str, Any]] = {}
    after_entry = (discovery or {}).get("after_entry") or {}
    mapping = [
        ("frames_csv", "frames.csv"),
        ("summary_json", "summary.json"),
    ]
    for label, fname in mapping:
        fpath = os.path.join(bench_raw_dir, fname)
        if os.path.islink(fpath) or not os.path.isfile(fpath):
            raise FileNotFoundError(f"Missing preserved raw benchmark artifact: {fpath}")
        digest, size_b = ox.sha256_file(fpath)
        expected_meta = after_entry.get(label)
        if expected_meta:
            if digest != expected_meta.get("sha256") or size_b != expected_meta.get("size_bytes"):
                raise ValueError(
                    f"Preserved raw artifact integrity mismatch for {fname}: "
                    f"got ({digest}, {size_b}) != discovery ({expected_meta.get('sha256')}, {expected_meta.get('size_bytes')})"
                )
        preserved[label] = {
            "source_path": os.path.join((discovery or {}).get("directory_path", ""), fname) if discovery else fpath,
            "preserved_path": fpath,
            "sha256": digest,
            "size_bytes": size_b,
        }
    return preserved


def _summarize_window_power(
    during_samples: List[Dict[str, Any]],
    bench_report: Optional[Dict[str, Any]],
) -> Optional[Dict[str, Any]]:
    cpu_iv: List[Tuple[float, float]] = []
    gpu_iv: List[Tuple[float, float]] = []
    for s in during_samples:
        for m in s.get("metrics", []):
            name = m.get("metric")
            val = m.get("value")
            dt = m.get("interval_s")
            av = m.get("availability")
            if val is None or dt is None or isinstance(val, bool) or isinstance(dt, bool):
                continue
            fv, fdt = float(val), float(dt)
            if fdt <= 0 or fv < 0 or av not in ("available", "experimental"):
                continue
            if name == "power.cpu.experimental":
                cpu_iv.append((fdt, fv))
            elif name == "power.gpu.experimental":
                gpu_iv.append((fdt, fv))

    if not cpu_iv or not gpu_iv:
        return None

    cpu_int = ox.direct_interval_energy_joules(cpu_iv)
    gpu_int = ox.direct_interval_energy_joules(gpu_iv)
    combined_j = cpu_int["total_joules"] + gpu_int["total_joules"]
    combined_w = cpu_int["mean_power_w"] + gpu_int["mean_power_w"]

    fs = (bench_report or {}).get("frame_stats") or {}
    r_frames = fs.get("rendered_frame_count")
    p_frames = fs.get("presentation_frame_count")
    return {
        "available": True,
        "is_estimate": True,
        "estimate_classification": "estimated_from_file_mtime_window",
        "scope_note": "CPU+GPU hardware domains only (IOReport filtered 2-channel, cross-validated in E3-01 on Mac17,2 build 25G332); excludes DRAM/SoC uncore/display/wall power.",
        "cpu_sample_count": len(cpu_iv),
        "gpu_sample_count": len(gpu_iv),
        "cpu_mean_w": cpu_int["mean_power_w"],
        "gpu_mean_w": gpu_int["mean_power_w"],
        "combined_cpu_gpu_mean_w": combined_w,
        "cpu_joules_estimate": cpu_int["total_joules"],
        "gpu_joules_estimate": gpu_int["total_joules"],
        "cpu_gpu_total_joules_estimate": combined_j,
        "cpu_gpu_j_per_rendered_frame_estimate": (combined_j / float(r_frames)) if r_frames else None,
        "cpu_gpu_j_per_presented_frame_estimate": (combined_j / float(p_frames)) if p_frames else None,
    }


def _postprocess_and_validate_trial(
    *,
    trial_dir: str,
    rec: ox.TrialRecord,
    rec_path: str,
    pre_snap: Dict[str, Any],
    post_snap: Dict[str, Any],
    cp_pid: Optional[int],
    click_prompt_epoch: float,
    repo_root: str,
    discovery: Optional[Dict[str, Any]],
    preserve_from_bench_dir: Optional[str],
    cli_bin: Optional[str] = None,
) -> Tuple[bool, Optional[str], Optional[Dict[str, Any]]]:
    """
    Shared post-processing & validation pipeline for live trials and recovered trials.
    Never modifies any existing files inside raw/.
    Returns (telemetry_invalidated, invalidation_reason, bench_report).
    """
    raw_dir = os.path.join(trial_dir, "raw")
    bench_raw_dir = os.path.join(raw_dir, "benchmark_artifact")
    od_jsonl = os.path.join(raw_dir, "overdrive_telemetry.jsonl")

    rec.post_config_snapshot = {"canonical_sha256": post_snap["canonical_settings_sha256"]}
    config_immutable = (pre_snap["canonical_settings_sha256"] == post_snap["canonical_settings_sha256"])
    config_diffs = ox.diff_config_snapshots(pre_snap, post_snap)

    if preserve_from_bench_dir is not None:
        if not os.path.exists(os.path.join(bench_raw_dir, "frames.csv")):
            preserved = ox.preserve_raw_artifacts(bench_raw_dir, benchmark_dir=preserve_from_bench_dir)
        else:
            preserved = _verify_preserved_benchmark_artifacts(bench_raw_dir, discovery)
    else:
        preserved = _verify_preserved_benchmark_artifacts(bench_raw_dir, discovery)
    rec.raw_artifacts = preserved

    cli_run = ox.run_overdrive_cli(
        ["bench", "parse", "--directory", bench_raw_dir, "--format", "json"],
        repo_root=repo_root,
        cli_bin=cli_bin,
    )
    bench_report = None
    bench_error = None
    if not cli_run["ok"]:
        bench_error = {
            "error_type": cli_run["error_type"],
            "exit_code": cli_run["exit_code"],
            "stderr": cli_run["stderr"],
        }
    else:
        bench_report = json.loads(cli_run["stdout"])

    if not os.path.isfile(od_jsonl):
        od_samples: List[Dict[str, Any]] = []
    else:
        od_text = ox.safe_read_text(od_jsonl, encoding="utf-8")
        od_samples = [json.loads(line) for line in od_text.splitlines() if line.strip()]

    telemetry_sync: Dict[str, Any] = {}
    telemetry_invalidated = False
    invalidation_reason: Optional[str] = None
    csv_path = os.path.join(bench_raw_dir, "frames.csv")
    sum_path = os.path.join(bench_raw_dir, "summary.json")
    csv_mtime = ox.safe_stat(csv_path).st_mtime
    sum_mtime = ox.safe_stat(sum_path).st_mtime

    power_summary: Optional[Dict[str, Any]] = None
    if not config_immutable:
        telemetry_invalidated = True
        invalidation_reason = f"config_mutated_mid_run({len(config_diffs)} diffs)"
    elif bench_error is not None or bench_report is None or bench_report.get("completeness_status") != "complete_verified":
        telemetry_invalidated = True
        invalidation_reason = f"benchmark_incomplete_or_parse_failed({bench_error or (bench_report or {}).get('completeness_status')})"
    elif not od_samples:
        telemetry_invalidated = True
        invalidation_reason = "empty_overdrive_telemetry"
    else:
        dur_s = float(bench_report["frame_stats"]["total_duration_s"])
        est_end_epoch = csv_mtime
        est_start_epoch = max(click_prompt_epoch, est_end_epoch - dur_s)

        last_s = od_samples[-1]
        last_wall = _parse_iso_epoch(last_s["wall_time_utc"])
        last_mono = int(last_s["monotonic_timestamp_ns"])
        w0_ns = int(last_mono - (last_wall - est_start_epoch) * 1e9)
        w1_ns = int(last_mono - (last_wall - est_end_epoch) * 1e9)
        rec.benchmark_window_ns = {"start_ns": w0_ns, "end_ns": w1_ns}
        if w1_ns > w0_ns:
            telemetry_sync = ox.align_telemetry_to_window(od_samples, w0_ns, w1_ns, expected_pid=cp_pid)
            during_samples = telemetry_sync.pop("during_samples", [])
            power_summary = _summarize_window_power(during_samples, bench_report)
            if telemetry_sync.get("pid_changed_during_window"):
                telemetry_invalidated = True
                invalidation_reason = "cyberpunk_pid_changed_during_benchmark"
            elif any(ox.is_elevated_thermal_state(s) for s in telemetry_sync.get("thermal_states_during", [])):
                telemetry_invalidated = True
                invalidation_reason = f"thermal_elevation_during_benchmark({telemetry_sync.get('thermal_states_during')})"
        else:
            telemetry_invalidated = True
            invalidation_reason = f"invalid_estimated_benchmark_window(w0={w0_ns}, w1={w1_ns})"

    if bench_report and "frame_stats" in bench_report:
        fs = bench_report["frame_stats"]
        rec.derived_metrics = {
            "recorded_frame_count": fs.get("recorded_frame_count"),
            "rendered_frame_count": fs.get("rendered_frame_count"),
            "generated_frame_count": fs.get("generated_frame_count"),
            "presentation_frame_count": fs.get("presentation_frame_count"),
            "frame_generation_status": fs.get("frame_generation_status"),
            "rendered_avg_fps": fs.get("rendered_avg_fps"),
            "presentation_avg_fps": fs.get("presentation_avg_fps"),
            "one_pct_low_fps_slowest_1pct_mean": fs.get("one_pct_low_fps_slowest_1pct_mean"),
            "p95_frame_time_ms": fs.get("p95_frame_time_ms"),
            "p99_frame_time_ms": fs.get("p99_frame_time_ms"),
            "total_duration_s": fs.get("total_duration_s"),
            "power_summary": power_summary,
        }

    trial_analysis = {
        "trial_id": rec.trial_id,
        "experiment_id": rec.experiment_id,
        "analyzed_at_utc": ox.utc_now_iso(),
        "window_is_estimate": True,
        "window_source": "estimated_from_file_mtime_and_prompt_epoch",
        "window_uncertainty_s": round(abs(sum_mtime - csv_mtime) + 1.0, 4),
        "config_status": {
            "pre_canonical_sha256": pre_snap["canonical_settings_sha256"],
            "post_canonical_sha256": post_snap["canonical_settings_sha256"],
            "config_immutable": config_immutable,
            "diffs": config_diffs,
            "summary": pre_snap["summary"],
        },
        "benchmark_parse": bench_report,
        "benchmark_parse_error": bench_error,
        "telemetry_sync": telemetry_sync,
        "power_summary": power_summary,
        "telemetry_invalidated": telemetry_invalidated,
        "invalidation_reason": invalidation_reason,
    }
    _atomic_write_json(os.path.join(trial_dir, "trial_analysis.json"), trial_analysis)
    return telemetry_invalidated, invalidation_reason, bench_report


def _record_postprocess_exception(
    *,
    trial_dir: str,
    rec: ox.TrialRecord,
    rec_path: str,
    exc: Exception,
) -> Dict[str, Any]:
    err_reason = f"postprocess_exception:{type(exc).__name__}:{exc}"
    err_payload = {
        "trial_id": rec.trial_id,
        "experiment_id": rec.experiment_id,
        "occurred_at_utc": ox.utc_now_iso(),
        "state_before_error": rec.state.value,
        "error_type": type(exc).__name__,
        "error_message": str(exc),
        "traceback": traceback.format_exc(),
    }
    _atomic_write_json(os.path.join(trial_dir, "postprocess_error.json"), err_payload)
    rec.validity_flags.append(f"postprocess_exception:{type(exc).__name__}")
    rec.invalidation_reason = err_reason
    if ox.TrialState.ABORTED in ox.ALLOWED_TRANSITIONS.get(rec.state, set()):
        rec.transition(ox.TrialState.ABORTED, err_reason[:240])
    _save_trial_record(rec_path, rec)
    return {
        "trial_id": rec.trial_id,
        "state": rec.state.value,
        "reason": err_reason,
        "postprocess_exception": True,
    }


def recover_existing_trial(
    *,
    experiment_id: str,
    trial_id: str,
    experiments_root: str,
    repo_root: str = REPO_ROOT,
    cli_bin: Optional[str] = None,
) -> Dict[str, Any]:
    """
    Recover a preserved interrupted/crashed trial (e.g. stuck in VALIDATING)
    from its existing raw/ evidence without touching or modifying raw/ files.
    """
    trial_dir = os.path.join(experiments_root, experiment_id, "trials", trial_id)
    rec_path = os.path.join(trial_dir, "trial_record.json")
    raw_dir = os.path.join(trial_dir, "raw")
    if not os.path.isfile(rec_path) or not os.path.isdir(raw_dir):
        raise FileNotFoundError(f"Cannot recover {trial_id}: missing trial_record.json or raw/ in {trial_dir}")

    with open(rec_path, encoding="utf-8") as f:
        rec = ox.TrialRecord.from_dict(json.load(f))

    pre_cfg_copy = os.path.join(raw_dir, "UserSettings.pre.json")
    post_cfg_copy = os.path.join(raw_dir, "UserSettings.post.json")
    if not os.path.isfile(pre_cfg_copy) or not os.path.isfile(post_cfg_copy):
        raise FileNotFoundError(f"Cannot recover {trial_id}: missing UserSettings.pre.json or UserSettings.post.json")

    pre_snap = ox.capture_cyberpunk_config_snapshot(pre_cfg_copy)
    post_snap = ox.capture_cyberpunk_config_snapshot(post_cfg_copy)

    disc_path = os.path.join(trial_dir, "benchmark_discovery.json")
    discovery = None
    if os.path.isfile(disc_path):
        with open(disc_path, encoding="utf-8") as f:
            discovery = json.load(f)

    cp_pid = None
    for g in (rec.preflight_report or {}).get("games_detection", []):
        if g.get("game_id") == "cyberpunk2077" and g.get("status") == "running" and g.get("pid"):
            cp_pid = int(g["pid"])
            break

    readiness_path = os.path.join(raw_dir, "readiness_timestamps.json")
    click_prompt_epoch = None
    if os.path.isfile(readiness_path):
        with open(readiness_path, encoding="utf-8") as f:
            r_doc = json.load(f)
        if r_doc.get("ready_utc"):
            click_prompt_epoch = _parse_iso_epoch(r_doc["ready_utc"])
    if click_prompt_epoch is None:
        click_prompt_epoch = _parse_iso_epoch(rec.created_at_utc)

    try:
        telemetry_invalidated, invalidation_reason, bench_report = _postprocess_and_validate_trial(
            trial_dir=trial_dir,
            rec=rec,
            rec_path=rec_path,
            pre_snap=pre_snap,
            post_snap=post_snap,
            cp_pid=cp_pid,
            click_prompt_epoch=click_prompt_epoch,
            repo_root=repo_root,
            discovery=discovery,
            preserve_from_bench_dir=None,
            cli_bin=cli_bin,
        )
        if telemetry_invalidated:
            if ox.TrialState.INVALIDATED in ox.ALLOWED_TRANSITIONS.get(rec.state, set()):
                rec.transition(ox.TrialState.INVALIDATED, invalidation_reason or "validation_failed")
            rec.invalidation_reason = invalidation_reason
            _save_trial_record(rec_path, rec)
            return {"trial_id": trial_id, "state": rec.state.value, "reason": invalidation_reason, "recovered": False}

        flag = "recovered_from_preserved_raw_after_postprocess_fix"
        if flag not in rec.validity_flags:
            rec.validity_flags.append(flag)
        if ox.TrialState.COMPLETE in ox.ALLOWED_TRANSITIONS.get(rec.state, set()):
            rec.transition(ox.TrialState.COMPLETE, "recovered_and_verified_from_raw")
        elif rec.state != ox.TrialState.COMPLETE:
            raise ValueError(f"Cannot transition recovered trial from {rec.state.value} to COMPLETE")
        _save_trial_record(rec_path, rec)

        fs = (bench_report or {}).get("frame_stats", {})
        print(
            f"[{trial_id}] RECOVERED & COMPLETE | rendered_fps={fs.get('rendered_avg_fps', 0):.2f} "
            f"| presentation_fps={fs.get('presentation_avg_fps', 0):.2f} "
            f"| 1pct_low={fs.get('one_pct_low_fps_slowest_1pct_mean', 0):.2f} "
            f"| p99={fs.get('p99_frame_time_ms', 0):.2f}ms"
        )
        return {"trial_id": trial_id, "state": rec.state.value, "recovered": True}
    except Exception as exc:
        return _record_postprocess_exception(trial_dir=trial_dir, rec=rec, rec_path=rec_path, exc=exc)


def _is_trial_complete_and_verified(trial_dir: str, expected_config_sha256: Optional[str]) -> bool:
    rec_path = os.path.join(trial_dir, "trial_record.json")
    an_path = os.path.join(trial_dir, "trial_analysis.json")
    if not os.path.isfile(rec_path) or not os.path.isfile(an_path):
        return False
    try:
        with open(rec_path, encoding="utf-8") as f:
            rec = json.load(f)
        with open(an_path, encoding="utf-8") as f:
            an = json.load(f)
    except (OSError, ValueError):
        return False

    if rec.get("state") != ox.TrialState.COMPLETE.value:
        return False
    bench = an.get("benchmark_parse") or {}
    cfg = an.get("config_status") or {}
    t_sync = an.get("telemetry_sync") or {}
    if bench.get("completeness_status") != "complete_verified":
        return False
    if cfg.get("config_immutable") is not True:
        return False
    if expected_config_sha256 and cfg.get("pre_canonical_sha256") != expected_config_sha256:
        return False
    if t_sync.get("pid_changed_during_window", False):
        return False
    if an.get("telemetry_invalidated", False):
        return False
    return True


def _resolve_resume_trial_slot(
    experiments_root: str,
    experiment_id: str,
    base_tid: str,
    expected_config_sha256: Optional[str],
) -> Tuple[Optional[str], Optional[str]]:
    """
    Determine whether base_tid replicate slot already has a verified COMPLETE trial
    (returns (None, complete_tid) to skip), or return a fresh non-existing trial_id
    (either base_tid or base_tid_attemptN preserving earlier failed directories untouched).
    """
    trials_parent = os.path.join(experiments_root, experiment_id, "trials")
    if not os.path.isdir(trials_parent):
        return base_tid, None

    pattern = re.compile(rf"^{re.escape(base_tid)}(?:_attempt(\d+))?$")
    matching: List[str] = []
    for name in sorted(ox.safe_listdir(trials_parent)):
        if pattern.match(name) and os.path.isdir(os.path.join(trials_parent, name)):
            matching.append(name)

    for cand in matching:
        if _is_trial_complete_and_verified(os.path.join(trials_parent, cand), expected_config_sha256):
            return None, cand

    if not matching:
        return base_tid, None

    attempt = 2
    while os.path.exists(os.path.join(trials_parent, f"{base_tid}_attempt{attempt}")):
        attempt += 1
    return f"{base_tid}_attempt{attempt}", None


def execute_single_trial(
    experiment_id: str,
    trial_id: str,
    condition_label: str,
    replicate_idx: int,
    experiments_root: str,
    expected_config_sha256: Optional[str],
    cooldown_seconds: int,
    wait_timeout_s: float,
    experimental_power: bool = False,
) -> Dict[str, Any]:
    trial_dir = ox.prepare_isolated_trial_dir(experiments_root, experiment_id, trial_id)
    raw_dir = os.path.join(trial_dir, "raw")
    rec_path = os.path.join(trial_dir, "trial_record.json")

    rec = ox.TrialRecord(
        trial_id=trial_id,
        experiment_id=experiment_id,
        condition_label=condition_label,
        replicate_index=replicate_idx,
    )
    _save_trial_record(rec_path, rec)

    # 1. Preflight
    rec.transition(ox.TrialState.PREFLIGHT, "running_preflight")
    _save_trial_record(rec_path, rec)

    pf = ox.run_preflight(REPO_ROOT)
    rec.preflight_report = pf
    if not pf.get("ok"):
        reason = f"preflight_cli_error:{pf.get('error_type')}"
        rec.transition(ox.TrialState.ABORTED, reason)
        rec.invalidation_reason = reason
        _save_trial_record(rec_path, rec)
        return {"trial_id": trial_id, "state": rec.state.value, "reason": reason, "detail": pf.get("error_detail")}

    if not pf.get("ac_power_attached"):
        rec.transition(ox.TrialState.ABORTED, "ac_power_disconnected")
        rec.invalidation_reason = "ac_power_disconnected"
        _save_trial_record(rec_path, rec)
        return {"trial_id": trial_id, "state": rec.state.value, "reason": "AC Power disconnected"}

    if any("lowpowermode         1" in l for l in pf.get("low_power_mode_raw", [])):
        rec.transition(ox.TrialState.ABORTED, "low_power_mode_enabled")
        rec.invalidation_reason = "low_power_mode_enabled"
        _save_trial_record(rec_path, rec)
        return {"trial_id": trial_id, "state": rec.state.value, "reason": "Low Power Mode enabled"}

    if ox.normalize_thermal_state(pf.get("thermal_state")) != "nominal":
        reason = f"thermal_not_nominal:{pf.get('thermal_state')}"
        rec.transition(ox.TrialState.ABORTED, reason)
        rec.invalidation_reason = reason
        _save_trial_record(rec_path, rec)
        return {"trial_id": trial_id, "state": rec.state.value, "reason": reason}

    cp_pid = None
    for g in pf.get("games_detection", []):
        if g.get("game_id") == "cyberpunk2077" and g.get("status") == "running" and g.get("pid"):
            cp_pid = int(g["pid"])
            break
    if cp_pid is None:
        rec.transition(ox.TrialState.ABORTED, "cyberpunk_not_running")
        rec.invalidation_reason = "cyberpunk_not_running"
        _save_trial_record(rec_path, rec)
        return {"trial_id": trial_id, "state": rec.state.value, "reason": "Cyberpunk 2077 not running at high confidence"}

    # Capture pre-config snapshot & check optional expected hash
    if not os.path.isfile(CFG_PATH):
        rec.transition(ox.TrialState.ABORTED, "missing_usersettings_json")
        rec.invalidation_reason = "missing_usersettings_json"
        _save_trial_record(rec_path, rec)
        return {"trial_id": trial_id, "state": rec.state.value, "reason": "UserSettings.json not found"}

    pre_cfg_copy = os.path.join(raw_dir, "UserSettings.pre.json")
    ox.safe_copy2(CFG_PATH, pre_cfg_copy)
    pre_snap = ox.capture_cyberpunk_config_snapshot(pre_cfg_copy)
    rec.pre_config_snapshot = {"canonical_sha256": pre_snap["canonical_settings_sha256"], "summary": pre_snap["summary"]}

    if expected_config_sha256 and pre_snap["canonical_settings_sha256"] != expected_config_sha256:
        reason = f"config_hash_mismatch_before_run(got={pre_snap['canonical_settings_sha256']}, expected={expected_config_sha256})"
        rec.transition(ox.TrialState.INVALIDATED, reason)
        rec.invalidation_reason = reason
        _save_trial_record(rec_path, rec)
        return {"trial_id": trial_id, "state": rec.state.value, "reason": reason}

    before_inv = ox.snapshot_benchmark_inventory(BENCH_ROOT)
    _atomic_write_json(
        os.path.join(trial_dir, "preflight_and_before.json"),
        {"preflight": pf, "pre_config": pre_snap, "before_benchmark_inventory": before_inv},
    )

    rec.transition(ox.TrialState.READY, "preflight_and_config_locked")
    _save_trial_record(rec_path, rec)

    # 2. Launch 1 Hz OVERDRIVE telemetry (no sudo; optional filtered --experimental-power)
    cli_bin = ox.resolve_overdrive_cli(REPO_ROOT)
    if not (os.path.isfile(cli_bin) and os.access(cli_bin, os.X_OK)):
        rec.transition(ox.TrialState.ABORTED, "missing_or_non_executable_cli_binary")
        rec.invalidation_reason = "missing_or_non_executable_cli_binary"
        _save_trial_record(rec_path, rec)
        return {"trial_id": trial_id, "state": rec.state.value, "reason": f"CLI binary unavailable at {cli_bin}"}

    od_jsonl = os.path.join(raw_dir, "overdrive_telemetry.jsonl")
    rec.transition(
        ox.TrialState.COLLECTING,
        "launching_1hz_experimental_power_telemetry" if experimental_power else "launching_default_1hz_telemetry",
    )
    _save_trial_record(rec_path, rec)

    telem_cmd = [cli_bin, "telemetry", "--interval-ms", "1000", "--continuous", "--format", "jsonl", "--pid", str(cp_pid), "--output", od_jsonl]
    if experimental_power:
        telem_cmd.insert(2, "--experimental-power")
    proc = subprocess.Popen(
        telem_cmd,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.PIPE,
        text=True,
    )

    try:
        readiness = _verify_telemetry_ready(od_jsonl, proc, timeout_s=10.0)
        _atomic_write_json(os.path.join(raw_dir, "readiness_timestamps.json"), readiness)
    except RuntimeError as exc:
        _stop_telemetry_proc(proc)
        rec.transition(ox.TrialState.ABORTED, str(exc))
        rec.invalidation_reason = str(exc)
        _save_trial_record(rec_path, rec)
        return {"trial_id": trial_id, "state": rec.state.value, "reason": str(exc)}

    print("\n" + "=" * 78)
    print(f"  >>> [{trial_id}] TELEMETRY READY — CLICK 'RUN BENCHMARK' IN CYBERPUNK 2077 ONCE <<<")
    print("=" * 78)
    print(f"Monitoring AC power, thermal state, and benchmark completion (timeout={wait_timeout_s:.0f}s)...")

    click_prompt_epoch = time.time()
    deadline = time.monotonic() + wait_timeout_s
    discovery: Optional[Dict[str, Any]] = None
    abort_reason: Optional[str] = None

    try:
        while True:
            if proc.poll() is not None:
                abort_reason = f"telemetry_exited_unexpectedly(code={proc.returncode})"
                break

            pmset_batt = subprocess.check_output(["pmset", "-g", "batt"], text=True)
            if "AC Power" not in pmset_batt:
                abort_reason = "charger_disconnected"
                break

            therm = _read_latest_thermal_state(od_jsonl)
            if ox.is_elevated_thermal_state(therm):
                print("\n" + "!" * 78, file=sys.stderr)
                print(f"  THERMAL SAFETY STOP TRIGGERED: thermal.state={therm}", file=sys.stderr)
                print("  >>> PLEASE STOP THE CYBERPUNK BENCHMARK NOW VIA IN-GAME CONTROLS (ESC) <<<", file=sys.stderr)
                print("!" * 78, file=sys.stderr)
                abort_reason = f"thermal_pressure_{therm}"
                break

            after_inv = ox.snapshot_benchmark_inventory(BENCH_ROOT)
            changed = ox.find_changed_benchmark_dirs(before_inv, after_inv)
            if len(changed) == 1:
                entry = after_inv[changed[0]]
                if entry.get("frames_csv") is not None and entry.get("summary_json") is not None:
                    discovery = ox.discover_updated_benchmark_dir(before_inv, BENCH_ROOT, stabilize_timeout_s=10.0, poll_interval_s=0.5)
                    break
            elif len(changed) > 1:
                abort_reason = f"ambiguous_multiple_benchmark_dirs:{changed}"
                break

            if time.monotonic() >= deadline:
                abort_reason = f"benchmark_wait_timeout_{wait_timeout_s:.0f}s"
                break
            time.sleep(1.0)
    except KeyboardInterrupt:
        _stop_telemetry_proc(proc)
        rec.transition(ox.TrialState.INTERRUPTED, "user_keyboard_interrupt")
        rec.invalidation_reason = "user_keyboard_interrupt"
        _save_trial_record(rec_path, rec)
        raise
    except Exception as exc:
        _stop_telemetry_proc(proc)
        return _record_postprocess_exception(trial_dir=trial_dir, rec=rec, rec_path=rec_path, exc=exc)
    finally:
        _stop_telemetry_proc(proc)

    if abort_reason is not None:
        rec.transition(ox.TrialState.ABORTED, abort_reason)
        rec.invalidation_reason = abort_reason
        _save_trial_record(rec_path, rec)
        return {"trial_id": trial_id, "state": rec.state.value, "reason": abort_reason}

    # 3. Validate benchmark, config immutability, and telemetry alignment (crash-safe)
    rec.transition(ox.TrialState.VALIDATING, "benchmark_detected_validating")
    _save_trial_record(rec_path, rec)

    try:
        post_cfg_copy = os.path.join(raw_dir, "UserSettings.post.json")
        ox.safe_copy2(CFG_PATH, post_cfg_copy)
        post_snap = ox.capture_cyberpunk_config_snapshot(post_cfg_copy)

        assert discovery is not None
        _atomic_write_json(os.path.join(trial_dir, "benchmark_discovery.json"), discovery)

        telemetry_invalidated, invalidation_reason, bench_report = _postprocess_and_validate_trial(
            trial_dir=trial_dir,
            rec=rec,
            rec_path=rec_path,
            pre_snap=pre_snap,
            post_snap=post_snap,
            cp_pid=cp_pid,
            click_prompt_epoch=click_prompt_epoch,
            repo_root=REPO_ROOT,
            discovery=discovery,
            preserve_from_bench_dir=discovery["directory_path"],
        )

        if telemetry_invalidated:
            rec.transition(ox.TrialState.INVALIDATED, invalidation_reason or "validation_failed")
            rec.invalidation_reason = invalidation_reason
            _save_trial_record(rec_path, rec)
            return {"trial_id": trial_id, "state": rec.state.value, "reason": invalidation_reason}

        # 4. Consistent Cooldown + Post-Cooldown Thermal Verification
        if cooldown_seconds > 0:
            rec.transition(ox.TrialState.COOLDOWN, f"cooldown_{cooldown_seconds}s")
            _save_trial_record(rec_path, rec)
            print(f"[{trial_id}] Benchmark verified complete. Starting {cooldown_seconds}s cooldown...")
            time.sleep(cooldown_seconds)
            post_pf = ox.run_preflight(REPO_ROOT)
            if post_pf.get("ok") and ox.normalize_thermal_state(post_pf.get("thermal_state")) != "nominal":
                rec.validity_flags.append(f"post_cooldown_thermal:{post_pf.get('thermal_state')}")

        rec.transition(ox.TrialState.COMPLETE, "trial_complete_verified")
        _save_trial_record(rec_path, rec)
        assert bench_report is not None
        fs = bench_report["frame_stats"]
        print(
            f"[{trial_id}] COMPLETE | rendered_fps={fs['rendered_avg_fps']:.2f} "
            f"| presentation_fps={fs.get('presentation_avg_fps', 0):.2f} "
            f"| 1pct_low={fs['one_pct_low_fps_slowest_1pct_mean']:.2f} "
            f"| p99={fs['p99_frame_time_ms']:.2f}ms"
        )
        return {"trial_id": trial_id, "state": rec.state.value}
    except Exception as exc:
        print(f"[{trial_id}] ERROR during post-processing ({type(exc).__name__}): {exc}", file=sys.stderr)
        return _record_postprocess_exception(trial_dir=trial_dir, rec=rec, rec_path=rec_path, exc=exc)


def _write_campaign_summary(experiment_id: str, experiments_root: str) -> str:
    summary = ac.analyze_campaign(experiment_id, experiments_root)
    out_path = os.path.join(experiments_root, experiment_id, f"{experiment_id.lower()}_campaign_summary.json")
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    _atomic_write_json(out_path, summary)
    return out_path


def plan_pending_trial_slots(
    *,
    experiments_root: str,
    experiment_id: str,
    condition_label: str,
    runs: int,
    start_replicate: int,
    prefix: Optional[str] = None,
    single_trial_id: Optional[str] = None,
    expected_config_sha256: Optional[str] = None,
    resume: bool = False,
) -> Tuple[List[Tuple[int, str]], List[Tuple[int, str]]]:
    """
    Resolve all requested replicate slots upfront into (pending_slots, skipped_slots).
    Each entry is (replicate_num, trial_id).
    """
    pending: List[Tuple[int, str]] = []
    skipped: List[Tuple[int, str]] = []
    for idx in range(runs):
        rep_num = start_replicate + idx
        if runs == 1 and single_trial_id:
            base_tid = single_trial_id
        else:
            pfx = prefix or f"{experiment_id}_{condition_label}"
            base_tid = f"{pfx}_r{rep_num}"

        if resume:
            tid, complete_tid = _resolve_resume_trial_slot(
                experiments_root,
                experiment_id,
                base_tid,
                expected_config_sha256,
            )
            if tid is None:
                assert complete_tid is not None
                skipped.append((rep_num, complete_tid))
                continue
        else:
            tid = base_tid
        pending.append((rep_num, tid))
    return pending, skipped


def effective_cooldown_for_slot(slot_index: int, total_pending: int, cooldown_seconds: int) -> int:
    """Apply inter-run cooldown only between consecutive trials, never after the final trial."""
    if total_pending <= 0 or slot_index >= total_pending - 1:
        return 0
    return max(0, int(cooldown_seconds))


def main() -> None:
    ox.reset_cancel()
    signal.signal(signal.SIGTERM, lambda _signum, _frame: ox.request_cancel())

    parser = argparse.ArgumentParser(description="Reusable OVERDRIVE non-sudo Phase 3 benchmark workflow.")
    parser.add_argument("--experiment-id", required=True)
    parser.add_argument("--condition-label", default="baseline_locked_1hz")
    parser.add_argument("--prefix", default=None, help="Trial ID prefix when running --runs > 1")
    parser.add_argument("--trial-id", default=None, help="Explicit single trial ID (for --runs 1)")
    parser.add_argument("--runs", type=int, default=1)
    parser.add_argument("--start-replicate", type=int, default=1)
    parser.add_argument("--expected-config-sha256", default=None)
    parser.add_argument("--cooldown-seconds", type=int, default=120)
    parser.add_argument("--wait-timeout-s", type=float, default=180.0)
    parser.add_argument("--experiments-root", default=os.path.join(PHASE3_DIR, "experiments"))
    parser.add_argument("--resume", action="store_true", help="Skip replicate slots that already have a COMPLETE verified trial; preserve earlier failed trials and use _attemptN.")
    parser.add_argument("--recover-trial", default=None, help="Recover an existing preserved trial ID from its raw/ evidence without running any new benchmark.")
    parser.add_argument("--experimental-power", action="store_true", help="Enable non-sudo filtered 2-channel IOReport CPU+GPU power sampling (for E3-06 efficiency campaigns).")
    args = parser.parse_args()

    if args.recover_trial:
        res = recover_existing_trial(
            experiment_id=args.experiment_id,
            trial_id=args.recover_trial,
            experiments_root=args.experiments_root,
            repo_root=REPO_ROOT,
        )
        print(f"Recovery result: {res}")
        out_path = _write_campaign_summary(args.experiment_id, args.experiments_root)
        print(f"Updated campaign summary: {out_path}")
        if not res.get("recovered"):
            sys.exit(1)
        return

    pending_slots, skipped_slots = plan_pending_trial_slots(
        experiments_root=args.experiments_root,
        experiment_id=args.experiment_id,
        condition_label=args.condition_label,
        runs=args.runs,
        start_replicate=args.start_replicate,
        prefix=args.prefix,
        single_trial_id=args.trial_id,
        expected_config_sha256=args.expected_config_sha256,
        resume=args.resume,
    )
    for rep_num, complete_tid in skipped_slots:
        print(f"[SKIP] {complete_tid} already COMPLETE & verified — skipping replicate r{rep_num}.")

    try:
        for pos, (rep_num, tid) in enumerate(pending_slots):
            trial_cooldown = effective_cooldown_for_slot(pos, len(pending_slots), args.cooldown_seconds)
            if args.cooldown_seconds > 0 and trial_cooldown == 0:
                print(f"[{tid}] Final trial in queue — post-final-trial cooldown will be skipped.")
            try:
                res = execute_single_trial(
                    experiment_id=args.experiment_id,
                    trial_id=tid,
                    condition_label=args.condition_label,
                    replicate_idx=rep_num,
                    experiments_root=args.experiments_root,
                    expected_config_sha256=args.expected_config_sha256,
                    cooldown_seconds=trial_cooldown,
                    wait_timeout_s=args.wait_timeout_s,
                    experimental_power=args.experimental_power,
                )
                print(f"Trial result: {res}")
            except KeyboardInterrupt:
                print("\nInterrupted by user; preserving campaign state and updating summary...", file=sys.stderr)
                raise
            except Exception as exc:
                print(f"[{tid}] Unhandled trial exception ({type(exc).__name__}): {exc}", file=sys.stderr)
                traceback.print_exc(file=sys.stderr)
    finally:
        out_path = _write_campaign_summary(args.experiment_id, args.experiments_root)
        print(f"Updated campaign summary: {out_path}")


if __name__ == "__main__":
    main()
