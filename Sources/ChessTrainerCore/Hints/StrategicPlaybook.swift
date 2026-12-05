import Foundation

/// A single distilled chess coaching card providing positional insight and move-finding guidance.
public struct CoachingCard: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let category: String
    public let priority: Int
    public let sources: [String]
    public let positionalInsight: String
    public let moveGuidance: String

    public init(
        id: String,
        title: String,
        category: String,
        priority: Int,
        sources: [String],
        positionalInsight: String,
        moveGuidance: String
    ) {
        self.id = id
        self.title = title
        self.category = category
        self.priority = priority
        self.sources = sources
        self.positionalInsight = positionalInsight
        self.moveGuidance = moveGuidance
    }

    /// Formats the card cleanly for LLM prompt grounding without leaking coordinates.
    public func formattedForPrompt() -> String {
        "- [\(title)] Position: \(positionalInsight) How to approach the move: \(moveGuidance)"
    }
}

private struct StrategicPlaybookDocument: Codable {
    let version: Int
    let description: String
    let cards: [CoachingCard]
}

/// Loads and queries the bundled library of classical & open-source chess coaching cards.
public final class StrategicPlaybook: Sendable {
    public let cards: [CoachingCard]
    private let cardsByID: [String: CoachingCard]

    public static let shared = StrategicPlaybook()

    public init(bundle: Bundle? = nil) {
        let resolvedBundle = bundle ?? .module
        let loaded = Self.loadCards(from: resolvedBundle)
        self.cards = loaded
        self.cardsByID = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0) })
    }

    /// Initializes a StrategicPlaybook directly from cards (useful for unit tests).
    public init(cards: [CoachingCard]) {
        self.cards = cards
        self.cardsByID = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0) })
    }

    public func card(forID id: String) -> CoachingCard? {
        cardsByID[id]
    }

    /// Resolves and ranks matching coaching cards for the given card IDs, boosting cards directly executed by the target move.
    public func resolveCards(
        forIDs ids: [String],
        boostedIDs: Set<String> = [],
        limit: Int? = nil
    ) -> [CoachingCard] {
        var seen = Set<String>()
        let uniqueOrdered = ids.enumerated().compactMap { index, id -> (Int, CoachingCard, Int)? in
            guard seen.insert(id).inserted, let card = cardsByID[id] else { return nil }
            let effectivePriority = card.priority + (boostedIDs.contains(id) ? 15 : 0)
            return (index, card, effectivePriority)
        }
        let sorted = uniqueOrdered.sorted { lhs, rhs in
            if lhs.2 != rhs.2 {
                return lhs.2 > rhs.2
            }
            return lhs.0 < rhs.0
        }.map(\.1)

        if let limit {
            return Array(sorted.prefix(max(0, limit)))
        }
        return sorted
    }

    private static func loadCards(from bundle: Bundle) -> [CoachingCard] {
        let candidateURLs: [URL?] = [
            bundle.url(forResource: "StrategicPlaybook", withExtension: "json", subdirectory: "Playbook"),
            bundle.url(forResource: "StrategicPlaybook", withExtension: "json", subdirectory: nil),
            bundle.resourceURL?.appendingPathComponent("Playbook/StrategicPlaybook.json")
        ]

        for candidate in candidateURLs {
            guard let url = candidate,
                  let data = try? Data(contentsOf: url),
                  let doc = try? JSONDecoder().decode(StrategicPlaybookDocument.self, from: data)
            else {
                continue
            }
            return doc.cards
        }
        return []
    }
}
