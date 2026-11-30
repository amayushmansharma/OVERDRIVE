# OVERDRIVE CLI Reference (`0.1.0-alpha.1`)

| Command | Purpose |
| :--- | :--- |
| `overdrive --help` | Display usage and notes. |
| `overdrive --version` | Print engine version (`0.1.0-alpha.1`). |
| `overdrive doctor [--format text\|json]` | Report host profile, runtime capabilities, and explicit exclusions. |
| `overdrive capabilities [--format text\|json] [--experimental-power]` | List available, unavailable, experimental, and excluded metrics. |
| `overdrive telemetry [--samples N \| --duration SEC \| --continuous] [--interval-ms 250..60000] [--format text\|jsonl] [--experimental-power] [--pid PID] [--output PATH]` | Sample hardware telemetry (defaults to 10 samples at 1000 ms). Refuses to overwrite existing `--output` files or write inside app bundles/containers. |
| `overdrive games detect [--format text\|json]` | Enumerate running/installed games via `NSWorkspace` + `libproc`. |
| `overdrive bench discover [--directory PATH] [--format text\|json]` | List historical Cyberpunk 2077 benchmark directories. |
| `overdrive bench parse (--directory PATH \| --frames PATH [--summary PATH]) [--allow-standalone] [--format text\|json]` | Validate and compute frame-time statistics for a benchmark run. |
| `overdrive bench compare --baseline PATH --candidate PATH [--category a\|b\|c\|d\|descriptive] [--format text\|json]` | Descriptive A/B comparison across two `complete_verified` runs. |

## Exit Codes
- `0`: Success | `2`: Invalid argument | `3`: Unsupported platform/capability | `4`: File/permission error | `5`: Invalid/incomplete benchmark | `6`: Runtime provider failure | `7`: Output/write failure | `130`: Interrupted (`SIGINT`/`SIGTERM`).
