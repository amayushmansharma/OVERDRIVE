#!/bin/zsh
set -euo pipefail

OUT_DIR="/Users/ayushmansharma/Downloads/FPS/OVERDRIVE/milestone-0/evidence/A09"
LOG_FILE="$OUT_DIR/A09_metal_hud_raw.log"
STATE_FILE="$OUT_DIR/A09_env_restoration.txt"

if pgrep -x "Cyberpunk2077" >/dev/null 2>&1; then
  echo "ERROR: Cyberpunk2077 is already running. Aborting safely."
  exit 1
fi

ORIG_HUD="$(/bin/launchctl getenv MTL_HUD_ENABLED || true)"
ORIG_LOG="$(/bin/launchctl getenv MTL_HUD_LOGGING_ENABLED || true)"

{
  echo "BEFORE_UTC=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "BEFORE_MTL_HUD_ENABLED=${ORIG_HUD:-<ABSENT>}"
  echo "BEFORE_MTL_HUD_LOGGING_ENABLED=${ORIG_LOG:-<ABSENT>}"
} > "$STATE_FILE"

LOG_PID=""
cleanup() {
  if [[ -n "$LOG_PID" ]] && kill -0 "$LOG_PID" 2>/dev/null; then
    kill "$LOG_PID" 2>/dev/null || true
    wait "$LOG_PID" 2>/dev/null || true
  fi
  if [[ -z "$ORIG_HUD" ]]; then
    /bin/launchctl unsetenv MTL_HUD_ENABLED || true
  else
    /bin/launchctl setenv MTL_HUD_ENABLED "$ORIG_HUD" || true
  fi
  if [[ -z "$ORIG_LOG" ]]; then
    /bin/launchctl unsetenv MTL_HUD_LOGGING_ENABLED || true
  else
    /bin/launchctl setenv MTL_HUD_LOGGING_ENABLED "$ORIG_LOG" || true
  fi
  {
    echo "AFTER_UTC=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "AFTER_MTL_HUD_ENABLED=$(/bin/launchctl getenv MTL_HUD_ENABLED || echo '<ABSENT>')"
    echo "AFTER_MTL_HUD_LOGGING_ENABLED=$(/bin/launchctl getenv MTL_HUD_LOGGING_ENABLED || echo '<ABSENT>')"
  } >> "$STATE_FILE"
}
trap cleanup EXIT INT TERM

/usr/bin/log stream --predicate 'eventMessage CONTAINS "metal-HUD"' --style compact > "$LOG_FILE" 2>&1 &
LOG_PID=$!
sleep 1

/bin/launchctl setenv MTL_HUD_ENABLED 1
/bin/launchctl setenv MTL_HUD_LOGGING_ENABLED 1
{
  echo "DURING_MTL_HUD_ENABLED=$(/bin/launchctl getenv MTL_HUD_ENABLED || echo '<ABSENT>')"
  echo "DURING_MTL_HUD_LOGGING_ENABLED=$(/bin/launchctl getenv MTL_HUD_LOGGING_ENABLED || echo '<ABSENT>')"
} >> "$STATE_FILE"

echo "Launching Cyberpunk2077.app..."
open -a /Applications/Cyberpunk2077.app

# Wait up to 25s for process + Metal rendering frames
sleep 25
pgrep -fl "Cyberpunk2077" > "$OUT_DIR/A09_process_info.txt" 2>&1 || echo "Not running" > "$OUT_DIR/A09_process_info.txt"

echo "Requesting graceful quit of Cyberpunk2077..."
osascript -e 'tell application "Cyberpunk2077" to quit' 2>/dev/null || true
sleep 5
if pgrep -x "Cyberpunk2077" >/dev/null 2>&1; then
  echo "Cyberpunk2077 still running after graceful quit request; sending SIGTERM to Cyberpunk2077 only."
  pkill -TERM -x "Cyberpunk2077" || true
  sleep 3
fi

echo "A09 capture finished. Lines captured: $(wc -l < "$LOG_FILE")"
