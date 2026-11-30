import Foundation

public struct KnownGameDefinition: Codable, Sendable, Equatable {
    public let gameId: String
    public let displayName: String
    public let bundleIdentifiers: [String]
    public let expectedExecutableName: String
    public let relativeBenchmarkSubpath: String?

    public init(
        gameId: String,
        displayName: String,
        bundleIdentifiers: [String],
        expectedExecutableName: String,
        relativeBenchmarkSubpath: String?
    ) {
        self.gameId = gameId
        self.displayName = displayName
        self.bundleIdentifiers = bundleIdentifiers
        self.expectedExecutableName = expectedExecutableName
        self.relativeBenchmarkSubpath = relativeBenchmarkSubpath
    }
}

public enum GameRegistry {
    /// Only verified integrations belong here. Never pad with untested games.
    public static let verifiedGames: [KnownGameDefinition] = [
        KnownGameDefinition(
            gameId: "cyberpunk2077",
            displayName: "Cyberpunk 2077",
            bundleIdentifiers: ["com.cdprojektred.cyberpunk"],
            expectedExecutableName: "Cyberpunk2077",
            relativeBenchmarkSubpath: "Library/Containers/com.cdprojektred.cyberpunk/Data/Library/Application Support/CD Projekt Red/Cyberpunk 2077/benchmarkResults"
        )
    ]

    public static let knownLauncherBundleIDs: Set<String> = [
        "com.valvesoftware.steam",
        "com.epicgames.EpicGamesLauncher",
        "com.gog.galaxy"
    ]

    public static func dynamicBenchmarkDirectory(for game: KnownGameDefinition, homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL? {
        guard let rel = game.relativeBenchmarkSubpath else { return nil }
        return homeDirectory.appendingPathComponent(rel, isDirectory: true)
    }
}
