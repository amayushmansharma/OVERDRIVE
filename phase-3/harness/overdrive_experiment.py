#!/usr/bin/env python3
"""
OVERDRIVE Phase 3 — Experimental Orchestration, Statistical & Energy Harness.
Pure Python 3 standard-library implementation interacting cleanly with the
native Swift Release CLI (`.build/release/overdrive`). Never modifies game files
and never invokes `sudo` silently.
"""

from __future__ import annotations

import errno
import hashlib
import json
import math
import os
import random
import shutil
import subprocess
import threading
import time
from dataclasses import asdict, dataclass, field
from datetime import datetime, timezone
from enum import Enum
from typing import Any, Callable, Dict, List, Optional, Sequence, Set, Tuple, TypeVar


_T = TypeVar("_T")
_CANCEL_EVENT = threading.Event()


def request_cancel() -> None:
    """Signal cooperative cancellation so bounded EINTR retries exit immediately."""
    _CANCEL_EVENT.set()


def reset_cancel() -> None:
    _CANCEL_EVENT.clear()


def is_cancel_requested() -> bool:
    return _CANCEL_EVENT.is_set()


def run_with_eintr_retry(
    fn: Callable[..., _T],
    *args: Any,
    max_retries: int = 3,
    retry_delay_s: float = 0.01,
    is_cancelled: Optional[Callable[[], bool]] = None,
    **kwargs: Any,
) -> _T:
    """
    Execute a filesystem operation with bounded retry on transient EINTR (InterruptedError).
    Respects cancellation and safety signals immediately: never catches KeyboardInterrupt
    and immediately re-raises if cancellation has been requested or retries are exhausted.
    """
    cancel_fn = is_cancelled or is_cancel_requested
    attempt = 0
    while True:
        if cancel_fn():
            raise InterruptedError(errno.EINTR, "Operation cancelled before filesystem call")
        try:
            return fn(*args, **kwargs)
        except OSError as exc:
            is_eintr = isinstance(exc, InterruptedError) or exc.errno == errno.EINTR
            if not is_eintr or cancel_fn() or attempt >= max_retries:
                raise
            attempt += 1
            if retry_delay_s > 0:
                time.sleep(retry_delay_s)


def safe_listdir(path: str, is_cancelled: Optional[Callable[[], bool]] = None) -> List[str]:
    return run_with_eintr_retry(os.listdir, path, is_cancelled=is_cancelled)


def safe_stat(path: str, is_cancelled: Optional[Callable[[], bool]] = None) -> os.stat_result:
    return run_with_eintr_retry(os.stat, path, is_cancelled=is_cancelled)


def safe_statvfs(path: str, is_cancelled: Optional[Callable[[], bool]] = None) -> os.statvfs_result:
    return run_with_eintr_retry(os.statvfs, path, is_cancelled=is_cancelled)


def safe_makedirs(path: str, exist_ok: bool = False, is_cancelled: Optional[Callable[[], bool]] = None) -> None:
    run_with_eintr_retry(os.makedirs, path, exist_ok=exist_ok, is_cancelled=is_cancelled)


def safe_copy2(src: str, dst: str, is_cancelled: Optional[Callable[[], bool]] = None) -> str:
    return run_with_eintr_retry(shutil.copy2, src, dst, is_cancelled=is_cancelled)


def safe_replace(src: str, dst: str, is_cancelled: Optional[Callable[[], bool]] = None) -> None:
    run_with_eintr_retry(os.replace, src, dst, is_cancelled=is_cancelled)


def safe_read_bytes(path: str, is_cancelled: Optional[Callable[[], bool]] = None) -> bytes:
    def _read() -> bytes:
        with open(path, "rb") as f:
            return f.read()
    return run_with_eintr_retry(_read, is_cancelled=is_cancelled)


def safe_read_text(path: str, encoding: str = "utf-8", is_cancelled: Optional[Callable[[], bool]] = None) -> str:
    def _read() -> str:
        with open(path, "r", encoding=encoding) as f:
            return f.read()
    return run_with_eintr_retry(_read, is_cancelled=is_cancelled)


def utc_now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: str, is_cancelled: Optional[Callable[[], bool]] = None) -> Tuple[str, int]:
    def _hash() -> Tuple[str, int]:
        h = hashlib.sha256()
        total = 0
        with open(path, "rb") as f:
            while True:
                chunk = f.read(65536)
                if not chunk:
                    break
                h.update(chunk)
                total += len(chunk)
        return h.hexdigest(), total
    return run_with_eintr_retry(_hash, is_cancelled=is_cancelled)


class TrialState(str, Enum):
    REGISTERED = "REGISTERED"
    AWAITING_APPROVAL = "AWAITING_APPROVAL"
    PREFLIGHT = "PREFLIGHT"
    READY = "READY"
    COLLECTING = "COLLECTING"
    VALIDATING = "VALIDATING"
    COOLDOWN = "COOLDOWN"
    COMPLETE = "COMPLETE"
    INTERRUPTED = "INTERRUPTED"
    INVALIDATED = "INVALIDATED"
    ABORTED = "ABORTED"
    BLOCKED = "BLOCKED"


ALLOWED_TRANSITIONS: Dict[TrialState, Set[TrialState]] = {
    TrialState.REGISTERED: {TrialState.AWAITING_APPROVAL, TrialState.PREFLIGHT, TrialState.BLOCKED, TrialState.ABORTED},
    TrialState.AWAITING_APPROVAL: {TrialState.PREFLIGHT, TrialState.BLOCKED, TrialState.ABORTED},
    TrialState.PREFLIGHT: {TrialState.READY, TrialState.BLOCKED, TrialState.INVALIDATED, TrialState.ABORTED},
    TrialState.READY: {TrialState.COLLECTING, TrialState.INTERRUPTED, TrialState.BLOCKED, TrialState.ABORTED},
    TrialState.COLLECTING: {TrialState.VALIDATING, TrialState.INTERRUPTED, TrialState.ABORTED, TrialState.INVALIDATED},
    TrialState.VALIDATING: {TrialState.COOLDOWN, TrialState.COMPLETE, TrialState.INVALIDATED, TrialState.ABORTED},
    TrialState.COOLDOWN: {TrialState.COMPLETE, TrialState.INTERRUPTED, TrialState.ABORTED, TrialState.INVALIDATED},
    TrialState.COMPLETE: set(),
    TrialState.INTERRUPTED: {TrialState.PREFLIGHT, TrialState.ABORTED, TrialState.INVALIDATED},
    TrialState.INVALIDATED: set(),
    TrialState.ABORTED: set(),
    TrialState.BLOCKED: {TrialState.AWAITING_APPROVAL, TrialState.PREFLIGHT, TrialState.ABORTED},
}


@dataclass
class StateTransitionEvent:
    from_state: Optional[str]
    to_state: str
    timestamp_utc: str
    reason: str


@dataclass
class ExperimentManifest:
    experiment_id: str
    title: str
    category: str
    hypothesis: str
    null_hypothesis: str
    status: str
    requires_sudo: bool
    requires_user_approval: bool
    approval_scope: str
    target_game_id: str
    fixed_controls: Dict[str, Any]
    independent_variable: Dict[str, Any]
    dependent_variables: List[str]
    planned_conditions: List[Dict[str, Any]]
    replicates_per_condition: int
    cooldown_seconds: int
    thermal_gate_max_state: int
    ac_power_required: bool
    artifacts_root: str
    notes: List[str] = field(default_factory=list)

    def to_dict(self) -> Dict[str, Any]:
        return asdict(self)

    @classmethod
    def from_dict(cls, data: Dict[str, Any]) -> "ExperimentManifest":
        return cls(**data)


@dataclass
class TrialRecord:
    trial_id: str
    experiment_id: str
    condition_label: str
    replicate_index: int
    state: TrialState = TrialState.REGISTERED
    created_at_utc: str = field(default_factory=utc_now_iso)
    state_history: List[StateTransitionEvent] = field(default_factory=list)
    preflight_report: Optional[Dict[str, Any]] = None
    pre_config_snapshot: Optional[Dict[str, Any]] = None
    post_config_snapshot: Optional[Dict[str, Any]] = None
    benchmark_window_ns: Optional[Dict[str, int]] = None
    raw_artifacts: Dict[str, Dict[str, Any]] = field(default_factory=dict)
    derived_metrics: Dict[str, Any] = field(default_factory=dict)
    validity_flags: List[str] = field(default_factory=list)
    invalidation_reason: Optional[str] = None

    def __post_init__(self) -> None:
        if isinstance(self.state, str):
            self.state = TrialState(self.state)
        if not self.state_history:
            self.state_history.append(
                StateTransitionEvent(
                    from_state=None,
                    to_state=self.state.value,
                    timestamp_utc=self.created_at_utc,
                    reason="trial_registered",
                )
            )

    def transition(self, target: TrialState, reason: str) -> None:
        allowed = ALLOWED_TRANSITIONS.get(self.state, set())
        if target not in allowed:
            raise ValueError(
                f"Illegal trial state transition {self.state.value} -> {target.value} (reason={reason})"
            )
        prev = self.state.value
        self.state = target
        self.state_history.append(
            StateTransitionEvent(
                from_state=prev,
                to_state=target.value,
                timestamp_utc=utc_now_iso(),
                reason=reason,
            )
        )

    def to_dict(self) -> Dict[str, Any]:
        d = asdict(self)
        d["state"] = self.state.value
        return d

    @classmethod
    def from_dict(cls, data: Dict[str, Any]) -> "TrialRecord":
        hist = [StateTransitionEvent(**e) if isinstance(e, dict) else e for e in data.get("state_history", [])]
        cp = dict(data)
        cp["state"] = TrialState(cp["state"])
        cp["state_history"] = hist
        return cls(**cp)


# ---- Strict UserSettings.json Configuration Snapshotter ----

TRACKED_RENDERING_GROUPS = {
    "/video/display",
    "/graphics/presets",
    "/graphics/raytracing",
    "/graphics/advanced",
    "/graphics/basic",
    "/graphics/performance",
    "/gameplay/performance",
    "/brightness",
}

NON_RENDERING_EXCLUDED_GROUPS = {
    "/controls",
    "/controls/fppcameramouse",
    "/controls/tppcameramouse",
    "/controls/fppcamerapad",
    "/controls/tppcamerapad",
    "/controls/vehicle",
    "/controls/controller",
    "/audio/volume",
    "/audio/dynamicrange",
    "/audio/misc",
    "/language",
    "/accessibility",
    "/accessibility/interface",
    "/accessibility/difficulty",
    "/accessibility/subtitles",
    "/accessibility/controls",
    "/interface",
    "/interface/hud",
    "/interface/hudSafezones",
    "/gallery/favorites",
    "/ui_to_remove",
    "/gameplay/difficulty",
    "/gameplay/misc",
    "/gameplay/radioport",
    "/gameplay/dlcContent",
    "/gameplay/hud",
    "/gameplay/muteholocalls",
    "/key_bindings/SettingsLocomotion",
    "/key_bindings/SettingsGeneral",
    "/key_bindings/SettingsBraindance",
    "/key_bindings/SettingsUI",
    "/key_bindings/SettingsVehicle",
}


def _reject_duplicate_keys(pairs: List[Tuple[str, Any]]) -> Dict[str, Any]:
    out: Dict[str, Any] = {}
    for k, v in pairs:
        if k in out:
            raise ValueError(f"Duplicate JSON key '{k}'")
        out[k] = v
    return out


def _canonical_token(val: Any) -> str:
    if isinstance(val, bool):
        return f"b:{'1' if val else '0'}"
    if isinstance(val, int):
        return f"i:{val}"
    if isinstance(val, float):
        if not math.isfinite(val):
            raise ValueError(f"Non-finite config float: {val}")
        norm = 0.0 if val == 0.0 else val
        return f"d:{norm:.9g}"
    if isinstance(val, str):
        return f"s:{val}"
    if val is None:
        return "null"
    raise ValueError(f"Unsupported composite config value: {type(val).__name__}")


def _canonical_representation(version: Any, groups: Dict[str, List[Dict[str, Any]]]) -> str:
    lines = [f"v:{version if version is not None else 'nil'}"]
    for gname in sorted(groups.keys()):
        lines.append(f"G[{gname}]")
        for opt in sorted(groups[gname], key=lambda o: o["name"]):
            idx = opt.get("index")
            ty = opt.get("type")
            tok = _canonical_token(opt.get("value"))
            lines.append(f"  {opt['name']}|{ty if ty is not None else 'nil'}|{tok}|idx={idx if idx is not None else 'nil'}")
    return "\n".join(lines)


def capture_cyberpunk_config_snapshot(path: str) -> Dict[str, Any]:
    if os.path.islink(path):
        raise ValueError(f"Symlink rejected for UserSettings.json: {path}")
    raw_hash, byte_size = sha256_file(path)
    text = safe_read_text(path, encoding="utf-8")
    root = json.loads(text, object_pairs_hook=_reject_duplicate_keys)
    if not isinstance(root, dict) or not isinstance(root.get("data"), list):
        raise ValueError("Malformed UserSettings.json structure")

    version = root.get("version")
    all_groups: Dict[str, List[Dict[str, Any]]] = {}
    rendering_groups: Dict[str, List[Dict[str, Any]]] = {}

    for grp in root["data"]:
        gname = grp["group_name"]
        opts = []
        for o in grp["options"]:
            opts.append({
                "group_name": gname,
                "name": o["name"],
                "type": o.get("type"),
                "value": o.get("value"),
                "index": o.get("index"),
            })
        opts.sort(key=lambda x: x["name"])
        all_groups[gname] = opts
        if gname in TRACKED_RENDERING_GROUPS or gname not in NON_RENDERING_EXCLUDED_GROUPS:
            rendering_groups[gname] = opts

    def lookup(g: str, n: str) -> Any:
        for o in rendering_groups.get(g, []):
            if o["name"] == n:
                return o.get("value")
        return None

    return {
        "source_path": path,
        "captured_at_utc": utc_now_iso(),
        "settings_version": version,
        "raw_file_sha256": raw_hash,
        "canonical_settings_sha256": sha256_bytes(_canonical_representation(version, rendering_groups).encode("utf-8")),
        "full_canonical_sha256": sha256_bytes(_canonical_representation(version, all_groups).encode("utf-8")),
        "file_size_bytes": byte_size,
        "summary": {
            "resolution": lookup("/video/display", "Resolution"),
            "window_mode": lookup("/video/display", "WindowMode"),
            "vsync": lookup("/video/display", "VSync"),
            "maximum_fps_on_off": lookup("/video/display", "MaximumFPS_OnOff"),
            "maximum_fps_value": lookup("/video/display", "MaximumFPS_Value"),
            "quick_presets": lookup("/graphics/presets", "QuickPresets"),
            "resolution_scaling": lookup("/graphics/presets", "ResolutionScaling"),
            "fsr2": lookup("/graphics/presets", "FSR2"),
            "fsr3": lookup("/graphics/presets", "FSR3"),
            "metalfx": lookup("/graphics/presets", "MetalFX"),
            "fsr3_frame_generation": lookup("/graphics/presets", "FSR3_FrameGeneration"),
            "frame_generation": lookup("/graphics/presets", "FrameGeneration"),
            "dynamic_resolution_scaling": lookup("/graphics/presets", "DynamicResolutionScaling"),
            "drs_target_fps": lookup("/graphics/presets", "DRS_TargetFPS"),
            "drs_min_resolution": lookup("/graphics/presets", "DRS_MinResolution"),
            "drs_max_resolution": lookup("/graphics/presets", "DRS_MaxResolution"),
            "texture_quality": lookup("/graphics/presets", "TextureQuality"),
            "ray_tracing": lookup("/graphics/raytracing", "RayTracing"),
            "crowd_density": lookup("/gameplay/performance", "CrowdDensity") or lookup("/graphics/performance", "CrowdDensity"),
            "field_of_view": lookup("/graphics/basic", "FieldOfView"),
            "global_illumination_range": lookup("/graphics/advanced", "GlobaIlluminationRange"),
        },
        "rendering_groups": rendering_groups,
    }


def diff_config_snapshots(pre: Dict[str, Any], post: Dict[str, Any]) -> List[Dict[str, Any]]:
    diffs = []
    b_groups = pre.get("rendering_groups", {})
    c_groups = post.get("rendering_groups", {})
    for gname in sorted(set(b_groups.keys()) | set(c_groups.keys())):
        b_map = {o["name"]: o for o in b_groups.get(gname, [])}
        c_map = {o["name"]: o for o in c_groups.get(gname, [])}
        for oname in sorted(set(b_map.keys()) | set(c_map.keys())):
            bo = b_map.get(oname)
            co = c_map.get(oname)
            b_val = None if bo is None else bo.get("value")
            c_val = None if co is None else co.get("value")
            b_idx = None if bo is None else bo.get("index")
            c_idx = None if co is None else co.get("index")
            if bo is None or co is None or b_val != c_val or b_idx != c_idx:
                diffs.append({
                    "group_name": gname,
                    "option_name": oname,
                    "pre_value": b_val,
                    "post_value": c_val,
                    "pre_index": b_idx,
                    "post_index": c_idx,
                })
    return diffs


# ---- Trial Isolation & Artifact Discovery / Non-Destructive Preservation ----

def prepare_isolated_trial_dir(experiments_root: str, experiment_id: str, trial_id: str) -> str:
    if not trial_id or "/" in trial_id or ".." in trial_id:
        raise ValueError(f"Invalid trial_id: {trial_id!r}")
    trials_parent = os.path.join(experiments_root, experiment_id, "trials")
    trial_dir = os.path.join(trials_parent, trial_id)
    if os.path.exists(trial_dir):
        raise FileExistsError(f"Refusing to reuse or overwrite existing trial directory: {trial_dir}")
    safe_makedirs(trial_dir, exist_ok=False)
    safe_makedirs(os.path.join(trial_dir, "raw"), exist_ok=False)
    return trial_dir


def list_benchmark_dirs(results_root: str) -> Set[str]:
    if not os.path.isdir(results_root):
        return set()
    return {
        name
        for name in safe_listdir(results_root)
        if os.path.isdir(os.path.join(results_root, name)) and not name.startswith(".")
    }


def _stat_artifact(path: str) -> Optional[Dict[str, Any]]:
    if os.path.islink(path) or not os.path.isfile(path):
        return None
    st = safe_stat(path)
    digest, size_b = sha256_file(path)
    return {
        "exists": True,
        "inode": st.st_ino,
        "size_bytes": size_b,
        "mtime_ns": getattr(st, "st_mtime_nsec", int(st.st_mtime * 1e9)),
        "sha256": digest,
    }


def snapshot_benchmark_inventory(results_root: str) -> Dict[str, Dict[str, Any]]:
    inventory: Dict[str, Dict[str, Any]] = {}
    for dname in sorted(list_benchmark_dirs(results_root)):
        dpath = os.path.join(results_root, dname)
        dir_st = safe_stat(dpath)
        inventory[dname] = {
            "dir_inode": dir_st.st_ino,
            "dir_mtime_ns": getattr(dir_st, "st_mtime_nsec", int(dir_st.st_mtime * 1e9)),
            "frames_csv": _stat_artifact(os.path.join(dpath, "frames.csv")),
            "summary_json": _stat_artifact(os.path.join(dpath, "summary.json")),
        }
    return inventory


def find_changed_benchmark_dirs(before_inventory: Dict[str, Any], after_inventory: Dict[str, Any]) -> List[str]:
    changed: List[str] = []
    for dname, after_entry in sorted(after_inventory.items()):
        has_both = (after_entry.get("frames_csv") is not None) and (after_entry.get("summary_json") is not None)
        if dname not in before_inventory:
            if after_entry.get("frames_csv") is not None or after_entry.get("summary_json") is not None:
                changed.append(dname)
            continue
        before_entry = before_inventory[dname]
        if (after_entry.get("frames_csv") != before_entry.get("frames_csv")) or (
            after_entry.get("summary_json") != before_entry.get("summary_json")
        ):
            if has_both or after_entry.get("frames_csv") is not None or after_entry.get("summary_json") is not None:
                changed.append(dname)
    return changed


def discover_updated_benchmark_dir(
    before_inventory: Dict[str, Any],
    results_root: str,
    stabilize_timeout_s: float = 10.0,
    poll_interval_s: float = 0.5,
) -> Dict[str, Any]:
    """
    Detect either a newly created directory OR an existing directory containing newly
    written/modified frames.csv or summary.json, waiting up to stabilize_timeout_s for
    writes to settle across two consecutive reads.
    """
    deadline = time.monotonic() + max(0.0, stabilize_timeout_s)
    prev_snap: Optional[Dict[str, Any]] = None
    stable_count = 0

    while True:
        after_inv = snapshot_benchmark_inventory(results_root)
        candidates = find_changed_benchmark_dirs(before_inventory, after_inv)

        if len(candidates) > 1:
            raise RuntimeError(f"Ambiguous benchmark discovery: multiple modified/new directories {candidates}")

        if len(candidates) == 1:
            cand_name = candidates[0]
            cand_entry = after_inv[cand_name]
            has_both = (cand_entry.get("frames_csv") is not None) and (cand_entry.get("summary_json") is not None)
            if has_both:
                if prev_snap == cand_entry:
                    stable_count += 1
                else:
                    prev_snap = cand_entry
                    stable_count = 1
                if stable_count >= 2 or stabilize_timeout_s <= 0:
                    return {
                        "directory_name": cand_name,
                        "directory_path": os.path.join(results_root, cand_name),
                        "discovery_kind": "new_directory" if cand_name not in before_inventory else "existing_directory_updated_artifacts",
                        "before_entry": before_inventory.get(cand_name),
                        "after_entry": cand_entry,
                    }

        if time.monotonic() >= deadline:
            break
        time.sleep(max(0.05, poll_interval_s))

    after_inv = snapshot_benchmark_inventory(results_root)
    candidates = find_changed_benchmark_dirs(before_inventory, after_inv)
    if len(candidates) == 0:
        raise RuntimeError(f"No new or updated benchmark artifacts appeared under {results_root}")
    if len(candidates) > 1:
        raise RuntimeError(f"Ambiguous benchmark discovery: multiple modified/new directories {candidates}")
    cand_name = candidates[0]
    cand_entry = after_inv[cand_name]
    if cand_entry.get("frames_csv") is None or cand_entry.get("summary_json") is None:
        raise RuntimeError(f"Incomplete benchmark artifacts in {cand_name} (missing frames.csv or summary.json)")
    return {
        "directory_name": cand_name,
        "directory_path": os.path.join(results_root, cand_name),
        "discovery_kind": "new_directory" if cand_name not in before_inventory else "existing_directory_updated_artifacts",
        "before_entry": before_inventory.get(cand_name),
        "after_entry": cand_entry,
    }


def discover_new_benchmark_dir(before_names: Set[str], results_root: str) -> str:
    before_inv = {name: {"frames_csv": None, "summary_json": None} for name in before_names}
    # Legacy caller expects only brand-new dirs; match existing dirs only if unlisted
    after_names = list_benchmark_dirs(results_root)
    new_names = sorted(after_names - before_names)
    if len(new_names) == 0:
        raise RuntimeError(f"No new benchmark directory appeared under {results_root}")
    if len(new_names) > 1:
        raise RuntimeError(f"Ambiguous benchmark discovery: multiple new directories {new_names}")
    return os.path.join(results_root, new_names[0])


def verify_collectors_readiness(
    od_jsonl_path: str,
    pm_plist_path: str,
    is_od_alive: Any,
    is_pm_alive: Any,
    timeout_s: float = 15.0,
    poll_interval_s: float = 0.2,
) -> Dict[str, Any]:
    """
    Wait until BOTH OVERDRIVE JSONL emits >= 1 valid JSON object AND powermetrics plist
    emits >= 1 complete </plist> document while both collector processes remain alive.
    Raises RuntimeError if either process exits prematurely or readiness times out.
    """
    deadline = time.monotonic() + max(0.0, timeout_s)
    od_ready_utc: Optional[str] = None
    pm_ready_utc: Optional[str] = None

    while True:
        if not is_od_alive():
            raise RuntimeError("collector_readiness_failed: OVERDRIVE collector exited before readiness")
        if not is_pm_alive():
            raise RuntimeError("collector_readiness_failed: powermetrics collector exited before readiness")

        if od_ready_utc is None and os.path.isfile(od_jsonl_path):
            try:
                content = safe_read_text(od_jsonl_path, encoding="utf-8")
                for line in content.splitlines():
                    line = line.strip()
                    if line:
                        obj = json.loads(line)
                        if isinstance(obj, dict) and "sample_index" in obj and "wall_time_utc" in obj:
                            od_ready_utc = utc_now_iso()
                            break
            except (OSError, ValueError):
                pass

        if pm_ready_utc is None and os.path.isfile(pm_plist_path):
            try:
                data = safe_read_bytes(pm_plist_path)
                if b"</plist>" in data:
                    pm_ready_utc = utc_now_iso()
            except OSError:
                pass

        if od_ready_utc is not None and pm_ready_utc is not None:
            return {
                "ready": True,
                "overdrive_ready_utc": od_ready_utc,
                "powermetrics_ready_utc": pm_ready_utc,
                "both_ready_utc": utc_now_iso(),
            }

        if time.monotonic() >= deadline:
            raise RuntimeError(
                f"collector_readiness_timeout after {timeout_s:.1f}s "
                f"(overdrive_ready={od_ready_utc is not None}, powermetrics_ready={pm_ready_utc is not None})"
            )
        time.sleep(max(0.02, poll_interval_s))


def preserve_raw_artifacts(
    trial_raw_dir: str,
    benchmark_dir: Optional[str] = None,
    usersettings_path: Optional[str] = None,
    extra_files: Optional[Dict[str, str]] = None,
) -> Dict[str, Dict[str, Any]]:
    safe_makedirs(trial_raw_dir, exist_ok=True)
    preserved: Dict[str, Dict[str, Any]] = {}

    def copy_checked(label: str, src: str, dst_name: str) -> None:
        if os.path.islink(src):
            raise ValueError(f"Refusing to preserve symlinked artifact {src}")
        if not os.path.isfile(src):
            raise FileNotFoundError(f"Missing artifact {src}")
        dst = os.path.join(trial_raw_dir, dst_name)
        if os.path.exists(dst):
            raise FileExistsError(f"Refusing to overwrite existing preserved artifact {dst}")
        safe_copy2(src, dst)
        src_hash, src_size = sha256_file(src)
        dst_hash, dst_size = sha256_file(dst)
        if src_hash != dst_hash or src_size != dst_size:
            raise IOError(f"Preservation checksum mismatch for {src} -> {dst}")
        preserved[label] = {
            "source_path": src,
            "preserved_path": dst,
            "sha256": dst_hash,
            "size_bytes": dst_size,
        }

    if benchmark_dir is not None:
        copy_checked("frames_csv", os.path.join(benchmark_dir, "frames.csv"), "frames.csv")
        copy_checked("summary_json", os.path.join(benchmark_dir, "summary.json"), "summary.json")
    if usersettings_path is not None:
        copy_checked("usersettings_json", usersettings_path, "UserSettings.snapshot.json")
    if extra_files:
        for label, src in extra_files.items():
            copy_checked(label, src, os.path.basename(src))
    return preserved


# ---- Swift JSONL Metric Schema Normalization & Boundary Synchronization ----

THERMAL_STATE_ORDER: Dict[str, int] = {
    "nominal": 0,
    "fair": 1,
    "serious": 2,
    "critical": 3,
}
THERMAL_INT_TO_LABEL: Dict[int, str] = {v: k for k, v in THERMAL_STATE_ORDER.items()}
THERMAL_ELEVATED_STATES: Set[str] = {"serious", "critical"}
MEMORY_PRESSURE_LEVELS: Set[str] = {"normal", "warn", "critical"}


def normalize_thermal_state(value: Any) -> Optional[str]:
    """
    Normalize OVERDRIVE thermal.state values from production Swift JSONL
    ('nominal', 'fair', 'serious', 'critical') or legacy numeric raw values (0..3).
    Never passes booleans through isinstance(v, int).
    """
    if value is None or isinstance(value, bool):
        return None
    if isinstance(value, int):
        return THERMAL_INT_TO_LABEL.get(value, f"unknown_{value}")
    if isinstance(value, str):
        norm = value.strip().lower()
        if not norm:
            return None
        if norm in THERMAL_STATE_ORDER:
            return norm
        if norm.isdigit():
            return THERMAL_INT_TO_LABEL.get(int(norm), f"unknown_{norm}")
        if norm == "unknown":
            return "unknown"
        return norm
    return f"unknown_{type(value).__name__}"


def is_elevated_thermal_state(value: Any) -> bool:
    norm = normalize_thermal_state(value)
    return norm in THERMAL_ELEVATED_STATES


def _thermal_sort_key(label: str) -> Tuple[int, str]:
    return (THERMAL_STATE_ORDER.get(label, 99), label)


def normalize_memory_pressure(value: Any) -> Optional[str]:
    if not isinstance(value, str):
        return None
    norm = value.strip().lower()
    return norm if norm else None


def extract_telemetry_sample_fields(sample: Dict[str, Any]) -> Dict[str, Any]:
    """
    Safely parse a single Swift TelemetrySample JSONL object without fragile raw casts.
    Validates metric value types against OVERDRIVE's Swift schema:
    - thermal.state: categorical string ('nominal' | 'fair' | 'serious' | 'critical')
    - memory.pressure.level: categorical string ('normal' | 'warn' | 'critical')
    - power.low_power_mode: boolean
    - numeric metrics: int/float (excluding bool) when value is not None
    """
    tp = sample.get("target_process")
    if not isinstance(tp, dict):
        tp = {}

    thermal_state: Optional[str] = None
    thermal_availability: Optional[str] = None
    memory_pressure: Optional[str] = None
    low_power_mode: Optional[bool] = None
    numeric_metrics: Dict[str, float] = {}

    for m in sample.get("metrics", []):
        if not isinstance(m, dict):
            continue
        name = m.get("metric")
        val = m.get("value")
        avail = m.get("availability")
        if name == "thermal.state":
            thermal_availability = avail
            if val is not None:
                thermal_state = normalize_thermal_state(val)
        elif name == "memory.pressure.level":
            if val is not None:
                memory_pressure = normalize_memory_pressure(val)
        elif name == "power.low_power_mode":
            if isinstance(val, bool):
                low_power_mode = val
        elif val is not None and not isinstance(val, bool) and isinstance(val, (int, float)):
            fval = float(val)
            if math.isfinite(fval):
                numeric_metrics[str(name)] = fval

    return {
        "monotonic_timestamp_ns": int(sample["monotonic_timestamp_ns"]),
        "wall_time_utc": sample.get("wall_time_utc"),
        "missed_deadline": bool(sample.get("missed_deadline", False)),
        "target_process": {
            "pid": tp.get("pid"),
            "start_time_sec": tp.get("start_time_sec"),
            "start_time_usec": tp.get("start_time_usec"),
        },
        "thermal_state": thermal_state,
        "thermal_availability": thermal_availability,
        "memory_pressure": memory_pressure,
        "low_power_mode": low_power_mode,
        "numeric_metrics": numeric_metrics,
    }


def align_telemetry_to_window(
    samples: Sequence[Dict[str, Any]],
    window_start_ns: int,
    window_end_ns: int,
    warmup_guard_ns: int = 0,
    expected_pid: Optional[int] = None,
) -> Dict[str, Any]:
    if window_end_ns <= window_start_ns:
        raise ValueError("window_end_ns must be strictly greater than window_start_ns")
    effective_start = window_start_ns + max(0, warmup_guard_ns)
    if effective_start >= window_end_ns:
        raise ValueError("Effective benchmark window after warmup_guard_ns is empty")

    pre, during, post = [], [], []
    observed_thermal_states: Set[str] = set()
    thermal_unavailable_samples = 0
    observed_memory_pressures: Set[str] = set()
    observed_low_power_modes: Set[bool] = set()
    missed_deadlines = 0
    pid_identities: Set[Tuple[Optional[int], Optional[int], Optional[int]]] = set()
    pid_mismatch = False

    for s in samples:
        parsed = extract_telemetry_sample_fields(s)
        ts = parsed["monotonic_timestamp_ns"]
        if ts < window_start_ns:
            pre.append(s)
        elif ts > window_end_ns:
            post.append(s)
        elif ts >= effective_start:
            during.append(s)
            if parsed["missed_deadline"]:
                missed_deadlines += 1
            tp = parsed["target_process"]
            pid_identities.add((tp.get("pid"), tp.get("start_time_sec"), tp.get("start_time_usec")))
            if expected_pid is not None and tp.get("pid") != expected_pid:
                pid_mismatch = True
            if parsed["thermal_state"] is not None:
                observed_thermal_states.add(parsed["thermal_state"])
            elif parsed["thermal_availability"] not in (None, "available"):
                thermal_unavailable_samples += 1
            if parsed["memory_pressure"] is not None:
                observed_memory_pressures.add(parsed["memory_pressure"])
            if parsed["low_power_mode"] is not None:
                observed_low_power_modes.add(parsed["low_power_mode"])

    window_s = (window_end_ns - effective_start) / 1e9
    covered_s = 0.0
    if len(during) >= 2:
        covered_s = (int(during[-1]["monotonic_timestamp_ns"]) - int(during[0]["monotonic_timestamp_ns"])) / 1e9

    return {
        "effective_start_ns": effective_start,
        "window_end_ns": window_end_ns,
        "window_duration_s": window_s,
        "covered_span_s": covered_s,
        "coverage_fraction": (covered_s / window_s) if window_s > 0 else 0.0,
        "pre_count": len(pre),
        "during_count": len(during),
        "post_count": len(post),
        "missed_deadlines_during": missed_deadlines,
        "thermal_states_during": sorted(observed_thermal_states, key=_thermal_sort_key),
        "thermal_unavailable_during_count": thermal_unavailable_samples,
        "memory_pressure_levels_during": sorted(observed_memory_pressures),
        "low_power_mode_during": sorted(observed_low_power_modes),
        "unique_pid_identities_during": [
            {"pid": p, "start_time_sec": sec, "start_time_usec": usec}
            for (p, sec, usec) in sorted(pid_identities, key=lambda x: (x[0] or -1, x[1] or -1, x[2] or -1))
        ],
        "pid_changed_during_window": len(pid_identities) > 1 or pid_mismatch,
        "during_samples": during,
    }


# ---- Energy Integration ----

def direct_interval_energy_joules(intervals: Sequence[Tuple[float, float]]) -> Dict[str, Any]:
    """
    Integrate interval-average power or direct energy counters across actual interval durations:
        E = sum(watts_i * dt_i) where each entry is (dt_s, interval_avg_watts).
    Use this (NEVER trapezoidal interpolation) for interval-average telemetry such as IOReport or powermetrics.
    """
    if not intervals:
        raise ValueError("Cannot integrate empty interval sequence")
    total_j = 0.0
    total_dt = 0.0
    watts_list: List[float] = []
    for idx, (dt, w) in enumerate(intervals):
        if not (math.isfinite(dt) and math.isfinite(w)) or dt <= 0 or w < 0:
            raise ValueError(f"Invalid interval sample at index {idx}: dt={dt}, w={w}")
        total_j += w * dt
        total_dt += dt
        watts_list.append(w)
    return {
        "integration_method": "direct_interval_product",
        "total_joules": total_j,
        "duration_s": total_dt,
        "mean_power_w": total_j / total_dt,
        "min_power_w": min(watts_list),
        "max_power_w": max(watts_list),
        "sample_count": len(intervals),
    }


def trapezoidal_energy_joules(
    points: Sequence[Tuple[float, float]],
    is_instantaneous_samples: bool = True,
) -> Dict[str, Any]:
    """
    Trapezoidal integration STRICTLY for genuinely instantaneous point-in-time power samples.
    Raises ValueError if called on interval-average telemetry (is_instantaneous_samples=False).
    """
    if not is_instantaneous_samples:
        raise ValueError(
            "Trapezoidal integration is forbidden for interval-average power; use direct_interval_energy_joules instead."
        )
    if len(points) < 2:
        raise ValueError("Need at least 2 (timestamp_s, watts) points for energy integration")
    total_j = 0.0
    watts_list: List[float] = []
    prev_t, prev_w = points[0]
    if not (math.isfinite(prev_t) and math.isfinite(prev_w)) or prev_w < 0:
        raise ValueError(f"Invalid initial power sample: {(prev_t, prev_w)}")
    watts_list.append(prev_w)

    for idx in range(1, len(points)):
        t, w = points[idx]
        if not (math.isfinite(t) and math.isfinite(w)) or w < 0:
            raise ValueError(f"Invalid power sample at index {idx}: {(t, w)}")
        dt = t - prev_t
        if dt <= 0:
            raise ValueError(f"Timestamps must be strictly increasing (index {idx}: {t} <= {prev_t})")
        total_j += 0.5 * (prev_w + w) * dt
        watts_list.append(w)
        prev_t, prev_w = t, w

    duration_s = points[-1][0] - points[0][0]
    return {
        "integration_method": "trapezoidal_instantaneous",
        "total_joules": total_j,
        "duration_s": duration_s,
        "mean_power_w": total_j / duration_s,
        "min_power_w": min(watts_list),
        "max_power_w": max(watts_list),
        "sample_count": len(points),
    }


def compute_energy_per_frame(
    total_joules: Optional[float],
    frame_count: int,
    is_power_calibrated: bool,
    config_valid: bool,
) -> Dict[str, Any]:
    if not is_power_calibrated:
        return {
            "energy_per_frame_joules": None,
            "frames_per_joule": None,
            "valid": False,
            "reason": "power_telemetry_uncalibrated_at_active_load",
        }
    if not config_valid:
        return {
            "energy_per_frame_joules": None,
            "frames_per_joule": None,
            "valid": False,
            "reason": "configuration_integrity_check_failed",
        }
    if total_joules is None or not math.isfinite(total_joules) or total_joules <= 0 or frame_count <= 0:
        return {
            "energy_per_frame_joules": None,
            "frames_per_joule": None,
            "valid": False,
            "reason": "invalid_energy_or_frame_count",
        }
    epf = total_joules / float(frame_count)
    return {
        "energy_per_frame_joules": epf,
        "frames_per_joule": float(frame_count) / total_joules,
        "valid": True,
        "reason": None,
    }


# ---- Statistical & Pareto Analysis Engine ----

def _percentile_sorted(sorted_vals: Sequence[float], p: float) -> float:
    idx = (p / 100.0) * (len(sorted_vals) - 1)
    lo = int(math.floor(idx))
    hi = int(math.ceil(idx))
    return sorted_vals[lo] * (1.0 - (idx - lo)) + sorted_vals[hi] * (idx - lo)


def summary_stats(values: Sequence[float]) -> Dict[str, Any]:
    if not values:
        raise ValueError("Cannot compute summary stats on empty sequence")
    clean = [float(v) for v in values]
    if any(not math.isfinite(v) for v in clean):
        raise ValueError("Non-finite value in summary_stats")
    s = sorted(clean)
    q25 = _percentile_sorted(s, 25.0)
    med = _percentile_sorted(s, 50.0)
    q75 = _percentile_sorted(s, 75.0)
    return {
        "n": len(clean),
        "median": med,
        "q25": q25,
        "q75": q75,
        "iqr": q75 - q25,
        "min": s[0],
        "max": s[-1],
        "mean": sum(clean) / len(clean),
    }


def mann_whitney_u(x: Sequence[float], y: Sequence[float]) -> Dict[str, Any]:
    n1, n2 = len(x), len(y)
    if n1 == 0 or n2 == 0:
        raise ValueError("Both samples must be non-empty for Mann-Whitney U")
    combined = [(float(v), 0) for v in x] + [(float(v), 1) for v in y]
    combined.sort(key=lambda pair: pair[0])

    ranks = [0.0] * len(combined)
    tie_counts: List[int] = []
    i = 0
    while i < len(combined):
        j = i + 1
        while j < len(combined) and combined[j][0] == combined[i][0]:
            j += 1
        count = j - i
        if count > 1:
            tie_counts.append(count)
        avg_rank = 0.5 * ((i + 1) + j)
        for k in range(i, j):
            ranks[k] = avg_rank
        i = j

    r1 = sum(ranks[idx] for idx, (_, grp) in enumerate(combined) if grp == 0)
    u1 = r1 - (n1 * (n1 + 1)) / 2.0
    u2 = (n1 * n2) - u1
    u_min = min(u1, u2)

    N = n1 + n2
    tie_corr = sum((t ** 3 - t) for t in tie_counts) / (N * (N - 1)) if N > 1 else 0.0
    var_u = (n1 * n2 / 12.0) * ((N + 1) - tie_corr)
    mean_u = (n1 * n2) / 2.0
    if var_u <= 0:
        z = 0.0
        p_two_sided = 1.0
    else:
        z = (u1 - mean_u) / math.sqrt(var_u)
        p_two_sided = min(1.0, math.erfc(abs(z) / math.sqrt(2.0)))

    # Rank-biserial correlation: +1 if every X > every Y, -1 if every X < every Y
    rank_biserial = (2.0 * u1) / (n1 * n2) - 1.0
    return {
        "n_x": n1,
        "n_y": n2,
        "u_x": u1,
        "u_y": u2,
        "u_min": u_min,
        "z_stat": z,
        "p_value_two_sided": p_two_sided,
        "rank_biserial_r": rank_biserial,
        "underpowered": min(n1, n2) < 4,
    }


def bootstrap_median_diff_ci(
    baseline: Sequence[float],
    candidate: Sequence[float],
    n_resamples: int = 2000,
    ci_level: float = 0.95,
    seed: int = 202603,
) -> Dict[str, Any]:
    if not baseline or not candidate:
        raise ValueError("Baseline and candidate must be non-empty")
    rng = random.Random(seed)
    b = [float(v) for v in baseline]
    c = [float(v) for v in candidate]
    nb, nc = len(b), len(c)

    diffs: List[float] = []
    rel_diffs: List[float] = []
    for _ in range(n_resamples):
        sb = sorted(b[rng.randrange(nb)] for _ in range(nb))
        sc = sorted(c[rng.randrange(nc)] for _ in range(nc))
        mb = _percentile_sorted(sb, 50.0)
        mc = _percentile_sorted(sc, 50.0)
        d = mc - mb
        diffs.append(d)
        if abs(mb) > 1e-12:
            rel_diffs.append((d / mb) * 100.0)

    diffs.sort()
    alpha = 1.0 - ci_level
    obs_mb = _percentile_sorted(sorted(b), 50.0)
    obs_mc = _percentile_sorted(sorted(c), 50.0)
    obs_diff = obs_mc - obs_mb

    rel_ci = None
    if len(rel_diffs) == n_resamples:
        rel_diffs.sort()
        rel_ci = [
            _percentile_sorted(rel_diffs, 100.0 * (alpha / 2.0)),
            _percentile_sorted(rel_diffs, 100.0 * (1.0 - alpha / 2.0)),
        ]

    return {
        "baseline_median": obs_mb,
        "candidate_median": obs_mc,
        "observed_median_diff": obs_diff,
        "ci_level": ci_level,
        "diff_ci_low": _percentile_sorted(diffs, 100.0 * (alpha / 2.0)),
        "diff_ci_high": _percentile_sorted(diffs, 100.0 * (1.0 - alpha / 2.0)),
        "relative_pct_ci": rel_ci,
        "n_resamples": n_resamples,
        "seed": seed,
    }


def benjamini_hochberg_fdr(p_values: Sequence[float]) -> List[float]:
    m = len(p_values)
    if m == 0:
        return []
    indexed = sorted(enumerate(p_values), key=lambda x: x[1])
    adjusted = [1.0] * m
    prev_q = 1.0
    for rank_idx in range(m - 1, -1, -1):
        orig_idx, p = indexed[rank_idx]
        rank = rank_idx + 1
        q = min(prev_q, (m * float(p)) / rank)
        q = max(0.0, min(1.0, q))
        adjusted[orig_idx] = q
        prev_q = q
    return adjusted


def pareto_frontier(
    items: Sequence[Dict[str, Any]],
    objectives: Sequence[Tuple[str, str]],
) -> List[Dict[str, Any]]:
    """
    Identify non-dominated items.
    objectives: list of (metric_key, "max" | "min")
    """
    for _, direction in objectives:
        if direction not in ("max", "min"):
            raise ValueError(f"Invalid optimization direction: {direction}")

    def dominates(a: Dict[str, Any], b: Dict[str, Any]) -> bool:
        strictly_better = False
        for key, direction in objectives:
            va = float(a[key])
            vb = float(b[key])
            if direction == "max":
                if va < vb:
                    return False
                if va > vb:
                    strictly_better = True
            else:
                if va > vb:
                    return False
                if va < vb:
                    strictly_better = True
        return strictly_better

    frontier = []
    for idx, cand in enumerate(items):
        dominated = any(dominates(other, cand) for jdx, other in enumerate(items) if idx != jdx)
        if not dominated:
            frontier.append(cand)
    return frontier


# ---- Safe Native CLI Runner & Preflight Checker (Read-Only) ----

def resolve_overdrive_cli(repo_root: str, cli_bin: Optional[str] = None) -> str:
    return cli_bin if cli_bin is not None else os.path.join(repo_root, ".build", "release", "overdrive")


def run_overdrive_cli(
    args: Sequence[str],
    repo_root: str,
    cli_bin: Optional[str] = None,
    timeout_s: Optional[float] = None,
) -> Dict[str, Any]:
    """
    Invoke the native OVERDRIVE CLI safely, returning structured diagnostics if the binary
    is missing, non-executable, times out, or exits non-zero. Never leaks uncaught FileNotFoundError.
    """
    binary = resolve_overdrive_cli(repo_root, cli_bin)
    if not os.path.exists(binary):
        return {
            "ok": False,
            "error_type": "missing_cli_binary",
            "binary_path": binary,
            "exit_code": None,
            "stdout": "",
            "stderr": f"Native OVERDRIVE CLI binary not found at {binary}",
        }
    if not os.path.isfile(binary) or not os.access(binary, os.X_OK):
        return {
            "ok": False,
            "error_type": "non_executable_cli_binary",
            "binary_path": binary,
            "exit_code": None,
            "stdout": "",
            "stderr": f"Native OVERDRIVE CLI binary is not executable at {binary}",
        }
    try:
        proc = subprocess.run([binary, *args], capture_output=True, text=True, timeout=timeout_s)
    except (FileNotFoundError, PermissionError, OSError) as exc:
        return {
            "ok": False,
            "error_type": "cli_spawn_os_error",
            "binary_path": binary,
            "exit_code": None,
            "stdout": "",
            "stderr": f"Failed to execute OVERDRIVE CLI binary ({type(exc).__name__}): {exc}",
        }
    except subprocess.TimeoutExpired as exc:
        return {
            "ok": False,
            "error_type": "cli_timeout",
            "binary_path": binary,
            "exit_code": None,
            "stdout": (exc.stdout or "") if isinstance(exc.stdout, str) else "",
            "stderr": f"OVERDRIVE CLI timed out after {timeout_s}s",
        }
    return {
        "ok": proc.returncode == 0,
        "error_type": None if proc.returncode == 0 else "cli_nonzero_exit",
        "binary_path": binary,
        "exit_code": proc.returncode,
        "stdout": proc.stdout,
        "stderr": proc.stderr,
    }


def run_preflight(repo_root: str, cli_bin: Optional[str] = None) -> Dict[str, Any]:
    doc_run = run_overdrive_cli(["doctor", "--format", "json"], repo_root=repo_root, cli_bin=cli_bin)
    if not doc_run["ok"]:
        return {
            "captured_at_utc": utc_now_iso(),
            "ok": False,
            "error_type": doc_run["error_type"],
            "error_detail": doc_run["stderr"],
            "binary_path": doc_run["binary_path"],
        }
    games_run = run_overdrive_cli(["games", "detect", "--format", "json"], repo_root=repo_root, cli_bin=cli_bin)
    if not games_run["ok"]:
        return {
            "captured_at_utc": utc_now_iso(),
            "ok": False,
            "error_type": games_run["error_type"],
            "error_detail": games_run["stderr"],
            "binary_path": games_run["binary_path"],
        }
    therm_run = run_overdrive_cli(["telemetry", "--samples", "1", "--interval-ms", "250", "--format", "jsonl"], repo_root=repo_root, cli_bin=cli_bin)
    if not therm_run["ok"]:
        return {
            "captured_at_utc": utc_now_iso(),
            "ok": False,
            "error_type": therm_run["error_type"],
            "error_detail": therm_run["stderr"],
            "binary_path": therm_run["binary_path"],
        }

    doctor = json.loads(doc_run["stdout"])
    games = json.loads(games_run["stdout"])
    pmset_out = subprocess.check_output(["pmset", "-g", "batt"], text=True).strip()
    low_power = subprocess.check_output(["pmset", "-g"], text=True)
    usersettings_path = os.path.expanduser(
        "~/Library/Containers/com.cdprojektred.cyberpunk/Data/Library/Application Support/CD Projekt Red/Cyberpunk 2077/UserSettings.json"
    )
    bench_root = os.path.expanduser(
        "~/Library/Containers/com.cdprojektred.cyberpunk/Data/Library/Application Support/CD Projekt Red/Cyberpunk 2077/benchmarkResults"
    )

    cfg_snap = capture_cyberpunk_config_snapshot(usersettings_path) if os.path.isfile(usersettings_path) else None
    stat_fs = safe_statvfs(repo_root)
    free_gb = (stat_fs.f_bavail * stat_fs.f_frsize) / (1024 ** 3)

    on_ac = "AC Power" in pmset_out
    cp_running = any(r.get("status") == "running" for r in games.get("results", []))
    thermal_line = [line.strip() for line in therm_run["stdout"].splitlines() if line.strip()]
    thermal_state = None
    if thermal_line:
        snap = json.loads(thermal_line[0])
        parsed = extract_telemetry_sample_fields(snap)
        thermal_state = parsed["thermal_state"]

    return {
        "captured_at_utc": utc_now_iso(),
        "ok": True,
        "host": doctor.get("host"),
        "overdrive_version": doctor.get("overdrive_version"),
        "ac_power_attached": on_ac,
        "pmset_batt": pmset_out,
        "low_power_mode_raw": [l.strip() for l in low_power.splitlines() if "lowpowermode" in l],
        "thermal_state": thermal_state,
        "free_disk_gb": round(free_gb, 2),
        "cyberpunk_running": cp_running,
        "games_detection": games.get("results"),
        "existing_benchmark_dirs": sorted(list_benchmark_dirs(bench_root)),
        "current_config_hashes": {
            "raw_file_sha256": cfg_snap["raw_file_sha256"],
            "canonical_settings_sha256": cfg_snap["canonical_settings_sha256"],
            "full_canonical_sha256": cfg_snap["full_canonical_sha256"],
            "summary": cfg_snap["summary"],
        } if cfg_snap else None,
    }
