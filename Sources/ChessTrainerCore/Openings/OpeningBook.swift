import Foundation

/// A matched chess opening from the Lichess ECO openings dataset.
public struct OpeningMatch: Sendable, Equatable, Codable {
    public let eco: String
    public let name: String
    public let pgn: String
    public let plyCount: Int

    public init(eco: String, name: String, pgn: String, plyCount: Int) {
        self.eco = eco
        self.name = name
        self.pgn = pgn
        self.plyCount = plyCount
    }

    public var displayTitle: String {
        "\(eco) · \(name)"
    }
}

/// Fast prefix-indexed ECO opening book backed by bundled Lichess TSV files.
public final class OpeningBook: Sendable {
    /// Keyed by space-joined normalized SAN moves (e.g. "e4 e5 Nf3 Nc6 Bc4").
    private let openingsByMoves: [String: OpeningMatch]
    public let entryCount: Int

    public static let shared = OpeningBook()

    public init(bundle: Bundle? = nil) {
        let resolvedBundle = bundle ?? .module
        var map: [String: OpeningMatch] = [:]
        let urls = Self.discoverTSVURLs(in: resolvedBundle)

        for url in urls {
            guard let content = try? String(contentsOf: url, encoding: .utf8) else { continue }
            Self.parseTSV(content, into: &map)
        }

        self.openingsByMoves = map
        self.entryCount = map.count
    }

    /// Initializes an OpeningBook from raw TSV strings (useful for unit tests).
    public init(tsvContents: [String]) {
        var map: [String: OpeningMatch] = [:]
        for content in tsvContents {
            Self.parseTSV(content, into: &map)
        }
        self.openingsByMoves = map
        self.entryCount = map.count
    }

    /// Returns the deepest opening matching a prefix of `sanMoves`.
    public func lookup(sanMoves: [String]) -> OpeningMatch? {
        guard !sanMoves.isEmpty else { return nil }
        let normalized = sanMoves.map(Self.normalizeSAN)

        for length in stride(from: normalized.count, through: 1, by: -1) {
            let key = normalized.prefix(length).joined(separator: " ")
            if let match = openingsByMoves[key] {
                return match
            }
        }
        return nil
    }

    // MARK: - Parsing

    private static func discoverTSVURLs(in bundle: Bundle) -> [URL] {
        if let urls = bundle.urls(forResourcesWithExtension: "tsv", subdirectory: "Openings"), !urls.isEmpty {
            return urls
        }
        if let urls = bundle.urls(forResourcesWithExtension: "tsv", subdirectory: nil), !urls.isEmpty {
            return urls
        }
        if let resourceURL = bundle.resourceURL {
            let openingsDir = resourceURL.appendingPathComponent("Openings")
            if let files = try? FileManager.default.contentsOfDirectory(at: openingsDir, includingPropertiesForKeys: nil) {
                return files.filter { $0.pathExtension.lowercased() == "tsv" }
            }
        }
        return []
    }

    private static func parseTSV(_ content: String, into map: inout [String: OpeningMatch]) {
        for rawLine in content.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            if line.hasPrefix("eco\t") { continue }

            let columns = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            guard columns.count == 3 else { continue }

            let eco = String(columns[0]).trimmingCharacters(in: .whitespaces)
            let name = String(columns[1]).trimmingCharacters(in: .whitespaces)
            let pgn = String(columns[2]).trimmingCharacters(in: .whitespaces)

            let moves = extractSANMoves(fromPGN: pgn)
            guard !moves.isEmpty else { continue }

            let key = moves.joined(separator: " ")
            map[key] = OpeningMatch(eco: eco, name: name, pgn: pgn, plyCount: moves.count)
        }
    }

    /// Extracts SAN moves from a PGN move sequence (e.g. "1. e4 e5 2. Nf3 Nc6").
    public static func extractSANMoves(fromPGN pgn: String) -> [String] {
        pgn.split(whereSeparator: \.isWhitespace).compactMap { tokenSub in
            let token = String(tokenSub)
            // Skip move numbers like "1.", "12.", "1..."
            if token.hasSuffix(".") || token.contains("...") {
                return nil
            }
            if let first = token.first, first.isNumber {
                return nil
            }
            return normalizeSAN(token)
        }
    }

    private static func normalizeSAN(_ san: String) -> String {
        san.trimmingCharacters(in: CharacterSet(charactersIn: "+#!?"))
    }
}
