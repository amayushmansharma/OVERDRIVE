# 06 — CLI Integration (Milestone 2.6)

**Status:** **Verified**  
**Raw Evidence:** `phase-2/evidence/cli/cli_outputs.txt`

- Implemented `overdrive` (`0.1.0-alpha.1`) with `--help`, `--version`, `doctor`, `capabilities`, `telemetry`, `games detect`, `bench discover`, `bench parse`, `bench compare`.
- `SIGPIPE` ignored and stdout/file write errors handled via `OverdriveError.outputSerializationFailure`.
- `SIGINT`/`SIGTERM` routed through `DispatchSource.makeSignalSource` to cancel active Swift `Task` cleanly and exit `130`.
- `SafeOutputFileWriter` uses `O_CREAT | O_EXCL | O_NOFOLLOW` to prevent overwriting existing files or following symlinks, and blocks writes inside game containers or `.app` bundles.
- `OverdriveCLITests` (`3/3` tests, invoking the compiled binary directly) pass.
