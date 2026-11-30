import Foundation
import OverdriveCore

public struct DiscoveredBenchmarkRun: Codable, Sendable, Equatable {
    public let directoryName: String
    public let directoryPath: String
    public let hasFramesCSV: Bool
    public let hasSummaryJSON: Bool
}

public enum BenchmarkDiscovery {
    public static let cyberpunkRelativePath = "Library/Containers/com.cdprojektred.cyberpunk/Data/Library/Application Support/CD Projekt Red/Cyberpunk 2077/benchmarkResults"

    public static func defaultCyberpunkResultsURL(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        homeDirectory.appendingPathComponent(cyberpunkRelativePath, isDirectory: true)
    }

    public static func discoverRuns(in rootDirectory: URL) throws -> [DiscoveredBenchmarkRun] {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: rootDirectory.path, isDirectory: &isDir), isDir.boolValue else {
            throw OverdriveError.malformedBenchmark("Benchmark results directory not found at \(rootDirectory.path)")
        }

        let entries: [URL]
        do {
            entries = try fm.contentsOfDirectory(at: rootDirectory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
        } catch {
            throw OverdriveError.permissionDenied("Cannot list benchmark directory \(rootDirectory.path): \(error.localizedDescription)")
        }

        var runs: [DiscoveredBenchmarkRun] = []
        for url in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let vals = try? url.resourceValues(forKeys: [.isDirectoryKey])
            guard vals?.isDirectory == true else { continue }
            let csv = fm.fileExists(atPath: url.appendingPathComponent("frames.csv").path)
            let sum = fm.fileExists(atPath: url.appendingPathComponent("summary.json").path)
            if csv || sum {
                runs.append(DiscoveredBenchmarkRun(
                    directoryName: url.lastPathComponent,
                    directoryPath: url.path,
                    hasFramesCSV: csv,
                    hasSummaryJSON: sum
                ))
            }
        }
        return runs
    }
}
