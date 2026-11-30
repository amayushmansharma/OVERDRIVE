#!/usr/bin/env bash
set -euo pipefail

# OVERDRIVE Phase 3 — Experiment E3-01 Hardened Interactive Collector (r2+)
# Enforces strict trial isolation, verified collector readiness, pre/post inventory
# benchmark discovery + stabilization, direct safety stops, and never force-kills Cyberpunk.

TRIAL_ID="E3-01_active_3d_r2"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --trial-id)
      TRIAL_ID="${2:-}"
      shift 2
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PHASE3_DIR="$(dirname "$SCRIPT_DIR")"
REPO_ROOT="$(dirname "$PHASE3_DIR")"
BIN="$REPO_ROOT/.build/release/overdrive"
BENCH_ROOT="$HOME/Library/Containers/com.cdprojektred.cyberpunk/Data/Library/Application Support/CD Projekt Red/Cyberpunk 2077/benchmarkResults"
CFG_PATH="$HOME/Library/Containers/com.cdprojektred.cyberpunk/Data/Library/Application Support/CD Projekt Red/Cyberpunk 2077/UserSettings.json"

# 1. Strict Trial Isolation (reject existing trial directories; never overwrite r1 or prior trials)
TRIAL_DIR="$(python3 -B -c '
import os, sys
sys.path.insert(0, sys.argv[1])
import overdrive_experiment as ox
print(ox.prepare_isolated_trial_dir(sys.argv[2], "E3-01", sys.argv[3]))
' "$PHASE3_DIR/harness" "$PHASE3_DIR/experiments" "$TRIAL_ID")"
RAW_DIR="$TRIAL_DIR/raw"
TRIAL_JSON="$TRIAL_DIR/trial_record.json"

update_trial_state() {
  local target_state="$1"
  local reason="$2"
  local invalid_reason="${3:-}"
  python3 -B -c '
import json, os, sys
sys.path.insert(0, sys.argv[1])
import overdrive_experiment as ox
path = sys.argv[2]
if os.path.isfile(path):
    rec = ox.TrialRecord.from_dict(json.load(open(path)))
else:
    rec = ox.TrialRecord(trial_id=sys.argv[3], experiment_id="E3-01", condition_label="active_3d_cross_validation", replicate_index=2)
rec.transition(ox.TrialState(sys.argv[4]), sys.argv[5])
if sys.argv[6]:
    rec.invalidation_reason = sys.argv[6]
with open(path, "w", encoding="utf-8") as f:
    json.dump(rec.to_dict(), f, indent=2)
' "$PHASE3_DIR/harness" "$TRIAL_JSON" "$TRIAL_ID" "$target_state" "$reason" "$invalid_reason"
}

# Initialize trial_record.json as REGISTERED -> PREFLIGHT
update_trial_state "PREFLIGHT" "starting_preflight_checks"

echo "[1/6] Running preflight checks for isolated trial '$TRIAL_ID'..."
BATT_OUT="$(pmset -g batt)"
echo "$BATT_OUT"
if ! echo "$BATT_OUT" | grep -q "AC Power"; then
  update_trial_state "ABORTED" "ac_power_disconnected_preflight" "ac_power_disconnected_preflight"
  echo "ABORT: Charger is NOT connected (AC Power required)." >&2
  exit 1
fi
if pmset -g | grep -E "lowpowermode[[:space:]]+1" >/dev/null; then
  update_trial_state "ABORTED" "low_power_mode_enabled_preflight" "low_power_mode_enabled_preflight"
  echo "ABORT: Low Power Mode is enabled." >&2
  exit 1
fi

THERM_PRE="$("$BIN" telemetry --samples 1 --interval-ms 250 --format jsonl | python3 -c '
import json, sys
s = json.loads(sys.stdin.readline())
for m in s["metrics"]:
    if m["metric"] == "thermal.state":
        print(m["value"])
')"
echo "Initial thermal.state: $THERM_PRE"
if [[ "$THERM_PRE" != "nominal" && "$THERM_PRE" != "0" ]]; then
  update_trial_state "ABORTED" "thermal_not_nominal_preflight($THERM_PRE)" "thermal_not_nominal_preflight"
  echo "ABORT: Thermal state is not nominal ($THERM_PRE). Allow Mac to cool before starting." >&2
  exit 1
fi

GAMES_JSON="$("$BIN" games detect --format json)"
CP_PID="$(python3 -c '
import json, sys
d = json.loads(sys.argv[1])
for r in d.get("results", []):
    if r.get("game_id") == "cyberpunk2077" and r.get("status") == "running" and r.get("pid"):
        print(r["pid"])
        sys.exit(0)
sys.exit(1)
' "$GAMES_JSON" || true)"

if [[ -z "$CP_PID" ]]; then
  update_trial_state "ABORTED" "cyberpunk_not_running_preflight" "cyberpunk_not_running_preflight"
  echo "ABORT: Cyberpunk 2077 is NOT running at high confidence. Launch it and open the built-in benchmark screen first." >&2
  exit 1
fi
echo "Verified Cyberpunk 2077 running: PID=$CP_PID"

echo "[2/6] Capturing pre-trial UserSettings.json snapshot & full benchmark inventory (inodes/sizes/hashes/mtimes)..."
cp -p "$CFG_PATH" "$RAW_DIR/UserSettings.pre.json"
python3 -B -c '
import json, os, sys
sys.path.insert(0, sys.argv[1])
import overdrive_experiment as ox
snap = ox.capture_cyberpunk_config_snapshot(sys.argv[2])
inv = ox.snapshot_benchmark_inventory(sys.argv[3])
with open(sys.argv[4], "w", encoding="utf-8") as f:
    json.dump({"pre_config": snap, "before_benchmark_inventory": inv}, f, indent=2)
print("Pre canonical SHA-256:", snap["canonical_settings_sha256"])
print("FSR3 Frame Generation:", snap["summary"].get("fsr3_frame_generation"), "| Resolution:", snap["summary"].get("resolution"))
' "$PHASE3_DIR/harness" "$RAW_DIR/UserSettings.pre.json" "$BENCH_ROOT" "$TRIAL_DIR/preflight_and_before.json"

update_trial_state "READY" "preflight_and_inventory_complete"

echo "[3/6] Please authenticate sudo manually for the bounded 90-second powermetrics reference run:"
if ! sudo -v; then
  update_trial_state "ABORTED" "sudo_authentication_failed" "sudo_authentication_failed"
  exit 1
fi

PM_PID=""
OD_PID=""

stop_collectors_and_verify() {
  if [[ -n "$OD_PID" ]] && kill -0 "$OD_PID" 2>/dev/null; then
    kill -INT "$OD_PID" 2>/dev/null || true
    for _ in $(seq 1 25); do
      kill -0 "$OD_PID" 2>/dev/null || break
      sleep 0.1
    done
    if kill -0 "$OD_PID" 2>/dev/null; then
      kill -TERM "$OD_PID" 2>/dev/null || true
    fi
    wait "$OD_PID" 2>/dev/null || true
  fi
  if [[ -n "$PM_PID" ]] && kill -0 "$PM_PID" 2>/dev/null; then
    sudo kill -INT "$PM_PID" 2>/dev/null || true
    for _ in $(seq 1 25); do
      kill -0 "$PM_PID" 2>/dev/null || break
      sleep 0.1
    done
    if kill -0 "$PM_PID" 2>/dev/null; then
      sudo kill -TERM "$PM_PID" 2>/dev/null || true
    fi
    wait "$PM_PID" 2>/dev/null || true
  fi
}

cleanup_on_signal() {
  echo "" >&2
  echo "SIGNAL RECEIVED: Safely stopping both collectors (Cyberpunk will NOT be touched)..." >&2
  stop_collectors_and_verify
  update_trial_state "INTERRUPTED" "user_or_system_signal_interrupt" "interrupted_by_signal" || true
  exit 130
}
trap cleanup_on_signal INT TERM

update_trial_state "COLLECTING" "launching_telemetry_and_powermetrics"
date -u +"%Y-%m-%dT%H:%M:%SZ" > "$RAW_DIR/collectors_start_utc.txt"

echo "[4/6] Starting OVERDRIVE (--experimental-power, 90 samples @ 1000 ms, --pid $CP_PID) and sudo powermetrics (-i 1000 -n 90 -f plist --samplers cpu_power,gpu_power,thermal)..."
"$BIN" telemetry --experimental-power --interval-ms 1000 --samples 90 --format jsonl --pid "$CP_PID" --output "$RAW_DIR/overdrive_telemetry.jsonl" >/dev/null &
OD_PID=$!

sudo powermetrics -i 1000 -n 90 -b 1 -f plist --samplers cpu_power,gpu_power,thermal > "$RAW_DIR/powermetrics_raw.plist" &
PM_PID=$!

# Strict readiness verification: abort safely if either collector dies or produces no valid sample within 15s
if ! python3 -B -c '
import json, os, sys
sys.path.insert(0, sys.argv[1])
import overdrive_experiment as ox
od_pid = int(sys.argv[4])
pm_pid = int(sys.argv[5])
def alive(pid):
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False
meta = ox.verify_collectors_readiness(
    sys.argv[2], sys.argv[3],
    lambda: alive(od_pid), lambda: alive(pm_pid),
    timeout_s=15.0, poll_interval_s=0.2
)
with open(sys.argv[6], "w", encoding="utf-8") as f:
    json.dump(meta, f, indent=2)
print("Readiness verified:", meta["both_ready_utc"])
' "$PHASE3_DIR/harness" "$RAW_DIR/overdrive_telemetry.jsonl" "$RAW_DIR/powermetrics_raw.plist" "$OD_PID" "$PM_PID" "$RAW_DIR/readiness_timestamps.json"; then
  echo "ABORT: Collector readiness check failed or timed out. Terminating collectors safely..." >&2
  stop_collectors_and_verify
  update_trial_state "ABORTED" "collector_readiness_timeout_or_failure" "collector_readiness_failed"
  exit 1
fi

echo ""
echo "================================================================================"
echo "  >>> BOTH COLLECTORS ACTIVE & VERIFIED — CLICK 'RUN BENCHMARK' IN CYBERPUNK 2077 NOW <<<"
echo "================================================================================"
echo "Collecting 90 seconds total (benchmark is ~64s). Monitoring AC power & thermal state..."

STOP_REASON=""
while kill -0 "$OD_PID" 2>/dev/null || kill -0 "$PM_PID" 2>/dev/null; do
  if ! pmset -g batt | grep -q "AC Power"; then
    STOP_REASON="charger_disconnected"
    break
  fi
  if [[ -s "$RAW_DIR/overdrive_telemetry.jsonl" ]]; then
    LATEST_THERM="$(tail -n 1 "$RAW_DIR/overdrive_telemetry.jsonl" | python3 -c '
import json, sys
try:
    s = json.loads(sys.stdin.read())
    for m in s.get("metrics", []):
        if m.get("metric") == "thermal.state":
            print(m.get("value", ""))
except Exception:
    pass
' || true)"
    if [[ "$LATEST_THERM" == "serious" || "$LATEST_THERM" == "critical" ]]; then
      STOP_REASON="thermal_pressure_${LATEST_THERM}"
      break
    fi
  fi
  sleep 2
done

if [[ -n "$STOP_REASON" ]]; then
  echo "" >&2
  echo "!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!" >&2
  echo "  SAFETY STOP TRIGGERED: $STOP_REASON" >&2
  if [[ "$STOP_REASON" == thermal_pressure_* ]]; then
    echo "  >>> PLEASE STOP THE CYBERPUNK BENCHMARK NOW USING NORMAL IN-GAME CONTROLS (ESC) <<<" >&2
  fi
  echo "  Collectors are shutting down cleanly. Cyberpunk process will NOT be force-killed." >&2
  echo "!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!" >&2
  echo "$STOP_REASON" > "$RAW_DIR/safety_stop_reason.txt"
  stop_collectors_and_verify
  update_trial_state "ABORTED" "safety_stop:$STOP_REASON" "$STOP_REASON"
  exit 1
fi

set +e
wait "$OD_PID"
OD_EXIT=$?
wait "$PM_PID"
PM_EXIT=$?
set -e
date -u +"%Y-%m-%dT%H:%M:%SZ" > "$RAW_DIR/collectors_end_utc.txt"
trap - INT TERM

if [[ "$OD_EXIT" -ne 0 || "$PM_EXIT" -ne 0 ]]; then
  echo "ABORT: Collector exited non-zero (overdrive=$OD_EXIT, powermetrics=$PM_EXIT)" >&2
  update_trial_state "ABORTED" "collector_nonzero_exit(od=$OD_EXIT,pm=$PM_EXIT)" "collector_failure"
  exit 1
fi

update_trial_state "VALIDATING" "collectors_completed_cleanly"

echo "[5/6] Capturing post-trial UserSettings.json snapshot & stabilized benchmark discovery..."
cp -p "$CFG_PATH" "$RAW_DIR/UserSettings.post.json"

BENCH_DISCOVERY_JSON="$TRIAL_DIR/benchmark_discovery.json"
if ! python3 -B -c '
import json, sys
sys.path.insert(0, sys.argv[1])
import overdrive_experiment as ox
before_inv = json.load(open(sys.argv[2]))["before_benchmark_inventory"]
res = ox.discover_updated_benchmark_dir(before_inv, sys.argv[3], stabilize_timeout_s=10.0, poll_interval_s=0.5)
with open(sys.argv[4], "w", encoding="utf-8") as f:
    json.dump(res, f, indent=2)
kind = res["discovery_kind"]
print("Discovered benchmark artifact:", res["directory_path"], f"({kind})")
' "$PHASE3_DIR/harness" "$TRIAL_DIR/preflight_and_before.json" "$BENCH_ROOT" "$BENCH_DISCOVERY_JSON"; then
  echo "INVALIDATED: Benchmark discovery failed after stabilization wait." >&2
  update_trial_state "INVALIDATED" "no_verified_benchmark_artifact_discovered" "no_benchmark_artifact"
  exit 1
fi

NEW_BENCH_DIR="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["directory_path"])' "$BENCH_DISCOVERY_JSON")"
mkdir -p "$RAW_DIR/benchmark_artifact"
cp -p "$NEW_BENCH_DIR/frames.csv" "$RAW_DIR/benchmark_artifact/frames.csv"
cp -p "$NEW_BENCH_DIR/summary.json" "$RAW_DIR/benchmark_artifact/summary.json"

echo "[6/6] Running E3-01 completeness & timestamp-aligned cross-validation analysis..."
python3 -B "$PHASE3_DIR/scripts/analyze_e3_01.py" \
  --powermetrics-plist "$RAW_DIR/powermetrics_raw.plist" \
  --overdrive-jsonl "$RAW_DIR/overdrive_telemetry.jsonl" \
  --pre-config "$RAW_DIR/UserSettings.pre.json" \
  --post-config "$RAW_DIR/UserSettings.post.json" \
  --benchmark-dir "$RAW_DIR/benchmark_artifact" \
  --out-json "$TRIAL_DIR/e3_01_analysis.json"

ANALYSIS_STATUS="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("analysis_status",""))' "$TRIAL_DIR/e3_01_analysis.json")"
if [[ "$ANALYSIS_STATUS" == "BENCHMARK_PARSE_FAILED" ]]; then
  update_trial_state "INVALIDATED" "benchmark_parser_rejected_artifact" "benchmark_parse_failed"
  echo "E3-01 trial '$TRIAL_ID' recorded BENCHMARK_PARSE_FAILED cleanly in $TRIAL_DIR/e3_01_analysis.json"
  exit 1
fi

update_trial_state "COMPLETE" "e3_01_analysis_written"
echo "E3-01 trial '$TRIAL_ID' complete in $TRIAL_DIR"
