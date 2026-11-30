#!/bin/zsh
set -euo pipefail

OUT_DIR="/Users/ayushmansharma/Downloads/FPS/OVERDRIVE/milestone-0/evidence/A08"
TMP_PM="$(mktemp /tmp/overdrive_pm_cal.XXXXXX.txt)"
trap 'rm -f "$TMP_PM"' EXIT

echo "Authenticating sudo first (not included in measurement window)..."
sudo -v

echo "Starting synchronized 5-second A-08 measurement..."
T_START_UTC="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
python3 -B /Users/ayushmansharma/Downloads/FPS/OVERDRIVE/milestone-0/probes/ioreport_v2.py 5 > "$OUT_DIR/A08_ioreport_raw.json" &
IOR_PID=$!

sudo powermetrics -i 1000 -n 5 --samplers cpu_power,gpu_power,thermal -o "$TMP_PM"
wait $IOR_PID
T_END_UTC="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

cp "$TMP_PM" "$OUT_DIR/A08_powermetrics_raw.txt"
{
  echo "A08_START_UTC=$T_START_UTC"
  echo "A08_END_UTC=$T_END_UTC"
} > "$OUT_DIR/A08_sync_meta.txt"
echo "A-08 complete! Saved to $OUT_DIR"
