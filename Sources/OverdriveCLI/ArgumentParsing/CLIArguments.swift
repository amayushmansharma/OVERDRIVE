import Foundation
import OverdriveCore
import OverdriveBenchmark

public enum OutputFormat: String, Sendable {
    case text
    case json
    case jsonl
}

public enum ParsedCommand: Sendable {
    case help
    case version
    case doctor(format: OutputFormat)
    case capabilities(format: OutputFormat, experimentalPower: Bool)
    case telemetry(
        intervalMs: Int,
        samples: Int?,
        durationSeconds: Double?,
        continuous: Bool,
        format: OutputFormat,
        experimentalPower: Bool,
        pid: Int32?,
        outputPath: String?
    )
    case gamesDetect(format: OutputFormat)
    case benchDiscover(directory: String?, format: OutputFormat)
    case benchParse(
        directory: String?,
        framesPath: String?,
        summaryPath: String?,
        allowStandalone: Bool,
        format: OutputFormat
    )
    case benchCompare(
        baselinePath: String,
        candidatePath: String,
        category: ComparisonCategory,
        format: OutputFormat
    )
}

public enum CLIArgumentParser {
    public static let helpText = """
    OVERDRIVE \(OverdriveVersion.version) — Native Apple Silicon Performance Telemetry & Benchmark Engine

    USAGE:
      overdrive --help | --version
      overdrive doctor [--format text|json]
      overdrive capabilities [--format text|json] [--experimental-power]
      overdrive telemetry [--samples N | --duration SEC | --continuous] [--interval-ms MS] [--format text|jsonl] [--experimental-power] [--pid PID] [--output PATH]
      overdrive games detect [--format text|json]
      overdrive bench discover [--directory PATH] [--format text|json]
      overdrive bench parse (--directory PATH | --frames PATH [--summary PATH]) [--allow-standalone] [--format text|json]
      overdrive bench compare --baseline PATH --candidate PATH [--category a|b|c|d|descriptive] [--format text|json]

    NOTES:
      - Pre-release early development engine. No GUI, no config writes, no automatic optimization.
      - --experimental-power opts into private IOReport (reference-cross-validated at idle on M5 only).
    """

    public static func parse(_ args: [String]) throws -> ParsedCommand {
        let argv = Array(args.dropFirst())
        guard let first = argv.first else {
            return .help
        }
        switch first {
        case "--help", "-h", "help":
            return .help
        case "--version", "-v":
            return .version
        case "doctor":
            return try parseDoctor(Array(argv.dropFirst()))
        case "capabilities":
            return try parseCapabilities(Array(argv.dropFirst()))
        case "telemetry":
            return try parseTelemetry(Array(argv.dropFirst()))
        case "games":
            guard argv.count >= 2 && argv[1] == "detect" else {
                throw OverdriveError.invalidArgument("Expected 'overdrive games detect'")
            }
            return try parseGamesDetect(Array(argv.dropFirst(2)))
        case "bench":
            guard argv.count >= 2 else {
                throw OverdriveError.invalidArgument("Expected subcommand: 'discover', 'parse', or 'compare'")
            }
            let sub = argv[1]
            let rest = Array(argv.dropFirst(2))
            switch sub {
            case "discover": return try parseBenchDiscover(rest)
            case "parse": return try parseBenchParse(rest)
            case "compare": return try parseBenchCompare(rest)
            default:
                throw OverdriveError.invalidArgument("Unknown bench subcommand '\(sub)'")
            }
        default:
            throw OverdriveError.invalidArgument("Unknown command '\(first)'. Run 'overdrive --help'.")
        }
    }

    private static func nextValue(_ args: [String], index: inout Int, flag: String) throws -> String {
        guard index + 1 < args.count else {
            throw OverdriveError.invalidArgument("Missing value for \(flag)")
        }
        index += 1
        return args[index]
    }

    private static func parseFormat(_ raw: String, allowed: [OutputFormat]) throws -> OutputFormat {
        guard let fmt = OutputFormat(rawValue: raw.lowercased()), allowed.contains(fmt) else {
            throw OverdriveError.invalidArgument("Unsupported format '\(raw)'. Allowed: \(allowed.map(\.rawValue).joined(separator: ", "))")
        }
        return fmt
    }

    private static func parseDoctor(_ args: [String]) throws -> ParsedCommand {
        var fmt: OutputFormat = .text
        var i = 0
        while i < args.count {
            switch args[i] {
            case "--format":
                fmt = try parseFormat(try nextValue(args, index: &i, flag: "--format"), allowed: [.text, .json])
            default:
                throw OverdriveError.invalidArgument("Unknown flag '\(args[i])' for doctor")
            }
            i += 1
        }
        return .doctor(format: fmt)
    }

    private static func parseCapabilities(_ args: [String]) throws -> ParsedCommand {
        var fmt: OutputFormat = .text
        var exp = false
        var i = 0
        while i < args.count {
            switch args[i] {
            case "--format":
                fmt = try parseFormat(try nextValue(args, index: &i, flag: "--format"), allowed: [.text, .json])
            case "--experimental-power":
                exp = true
            default:
                throw OverdriveError.invalidArgument("Unknown flag '\(args[i])' for capabilities")
            }
            i += 1
        }
        return .capabilities(format: fmt, experimentalPower: exp)
    }

    private static func parseTelemetry(_ args: [String]) throws -> ParsedCommand {
        var intervalMs = 1000
        var samples: Int? = nil
        var duration: Double? = nil
        var continuous = false
        var fmt: OutputFormat = .text
        var exp = false
        var pid: Int32? = nil
        var outputPath: String? = nil

        var i = 0
        while i < args.count {
            switch args[i] {
            case "--interval-ms":
                let raw = try nextValue(args, index: &i, flag: "--interval-ms")
                guard let v = Int(raw), v >= 250 && v <= 60_000 else {
                    throw OverdriveError.invalidArgument("--interval-ms must be an integer between 250 and 60000")
                }
                intervalMs = v
            case "--samples":
                let raw = try nextValue(args, index: &i, flag: "--samples")
                guard let v = Int(raw), v > 0 && v <= 1_000_000 else {
                    throw OverdriveError.invalidArgument("--samples must be a positive integer")
                }
                samples = v
            case "--duration":
                let raw = try nextValue(args, index: &i, flag: "--duration")
                guard let v = Double(raw), v.isFinite && v > 0 && v <= 86_400 else {
                    throw OverdriveError.invalidArgument("--duration must be a positive finite number of seconds (<= 86400)")
                }
                duration = v
            case "--continuous":
                continuous = true
            case "--format":
                fmt = try parseFormat(try nextValue(args, index: &i, flag: "--format"), allowed: [.text, .jsonl])
            case "--experimental-power":
                exp = true
            case "--pid":
                let raw = try nextValue(args, index: &i, flag: "--pid")
                guard let v = Int32(raw), v > 0 else {
                    throw OverdriveError.invalidArgument("--pid must be a positive integer")
                }
                pid = v
            case "--output":
                outputPath = try nextValue(args, index: &i, flag: "--output")
            default:
                throw OverdriveError.invalidArgument("Unknown flag '\(args[i])' for telemetry")
            }
            i += 1
        }

        let modeCount = (samples != nil ? 1 : 0) + (duration != nil ? 1 : 0) + (continuous ? 1 : 0)
        if modeCount > 1 {
            throw OverdriveError.invalidArgument("Specify at most one of --samples, --duration, or --continuous")
        }
        if modeCount == 0 {
            samples = 10 // Finite default observation session
        }
        return .telemetry(
            intervalMs: intervalMs,
            samples: samples,
            durationSeconds: duration,
            continuous: continuous,
            format: fmt,
            experimentalPower: exp,
            pid: pid,
            outputPath: outputPath
        )
    }

    private static func parseGamesDetect(_ args: [String]) throws -> ParsedCommand {
        var fmt: OutputFormat = .text
        var i = 0
        while i < args.count {
            switch args[i] {
            case "--format":
                fmt = try parseFormat(try nextValue(args, index: &i, flag: "--format"), allowed: [.text, .json])
            default:
                throw OverdriveError.invalidArgument("Unknown flag '\(args[i])' for games detect")
            }
            i += 1
        }
        return .gamesDetect(format: fmt)
    }

    private static func parseBenchDiscover(_ args: [String]) throws -> ParsedCommand {
        var dir: String? = nil
        var fmt: OutputFormat = .text
        var i = 0
        while i < args.count {
            switch args[i] {
            case "--directory":
                dir = try nextValue(args, index: &i, flag: "--directory")
            case "--format":
                fmt = try parseFormat(try nextValue(args, index: &i, flag: "--format"), allowed: [.text, .json])
            default:
                throw OverdriveError.invalidArgument("Unknown flag '\(args[i])' for bench discover")
            }
            i += 1
        }
        return .benchDiscover(directory: dir, format: fmt)
    }

    private static func parseBenchParse(_ args: [String]) throws -> ParsedCommand {
        var dir: String? = nil
        var frames: String? = nil
        var summary: String? = nil
        var standalone = false
        var fmt: OutputFormat = .text
        var i = 0
        while i < args.count {
            switch args[i] {
            case "--directory":
                dir = try nextValue(args, index: &i, flag: "--directory")
            case "--frames":
                frames = try nextValue(args, index: &i, flag: "--frames")
            case "--summary":
                summary = try nextValue(args, index: &i, flag: "--summary")
            case "--allow-standalone":
                standalone = true
            case "--format":
                fmt = try parseFormat(try nextValue(args, index: &i, flag: "--format"), allowed: [.text, .json])
            default:
                throw OverdriveError.invalidArgument("Unknown flag '\(args[i])' for bench parse")
            }
            i += 1
        }
        if dir != nil && (frames != nil || summary != nil) {
            throw OverdriveError.invalidArgument("Cannot combine --directory with --frames/--summary")
        }
        if dir == nil && frames == nil {
            throw OverdriveError.invalidArgument("Provide --directory or --frames")
        }
        return .benchParse(directory: dir, framesPath: frames, summaryPath: summary, allowStandalone: standalone, format: fmt)
    }

    private static func parseBenchCompare(_ args: [String]) throws -> ParsedCommand {
        var base: String? = nil
        var cand: String? = nil
        var cat: ComparisonCategory = .descriptiveOnly
        var fmt: OutputFormat = .text
        var i = 0
        while i < args.count {
            switch args[i] {
            case "--baseline":
                base = try nextValue(args, index: &i, flag: "--baseline")
            case "--candidate":
                cand = try nextValue(args, index: &i, flag: "--candidate")
            case "--category":
                let raw = try nextValue(args, index: &i, flag: "--category").lowercased()
                switch raw {
                case "a", "equivalent_visual_quality": cat = .equivalentVisualQuality
                case "b", "equivalent_performance": cat = .equivalentPerformance
                case "c", "quality_performance_tradeoff": cat = .qualityPerformanceTradeoff
                case "d", "frame_rate_efficiency": cat = .frameRateEfficiency
                case "descriptive", "descriptive_only": cat = .descriptiveOnly
                default:
                    throw OverdriveError.invalidArgument("Unknown category '\(raw)'. Use a, b, c, d, or descriptive.")
                }
            case "--format":
                fmt = try parseFormat(try nextValue(args, index: &i, flag: "--format"), allowed: [.text, .json])
            default:
                throw OverdriveError.invalidArgument("Unknown flag '\(args[i])' for bench compare")
            }
            i += 1
        }
        guard let b = base, let c = cand else {
            throw OverdriveError.invalidArgument("Both --baseline and --candidate are required")
        }
        return .benchCompare(baselinePath: b, candidatePath: c, category: cat, format: fmt)
    }
}
