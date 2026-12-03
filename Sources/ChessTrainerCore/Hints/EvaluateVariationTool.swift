import ChessKit
import Foundation
import FoundationModels

/// Foundation Models tool allowing the on-device model to ask Stockfish "what if I play X?"
/// so it never invents variations.
@available(iOS 26.0, macOS 26.0, *)
public struct EvaluateVariationTool: Tool {
    public let name = "evaluate_variation"
    public let description = "Ask Stockfish to evaluate a candidate chess move in SAN from the current position and return the objective evaluation and opponent's best reply."

    public struct Arguments: Generable, Sendable {
        public var moveSAN: String

        public init(moveSAN: String = "") {
            self.moveSAN = moveSAN
        }

        public init(_ content: GeneratedContent) throws {
            self.moveSAN = try content.value(String.self, forProperty: "moveSAN")
        }

        public var generatedContent: GeneratedContent {
            GeneratedContent(properties: ["moveSAN": moveSAN])
        }

        public static var generationSchema: GenerationSchema {
            GenerationSchema(
                type: Self.self,
                description: "Arguments for evaluating a candidate chess move.",
                properties: [
                    GenerationSchema.Property(
                        name: "moveSAN",
                        description: "A single legal chess move in Standard Algebraic Notation, such as Nf3, e4, or O-O.",
                        type: String.self
                    )
                ]
            )
        }
    }

    private let fen: String
    private let engine: any ChessEngineProtocol

    public init(fen: String, engine: any ChessEngineProtocol) {
        self.fen = fen
        self.engine = engine
    }

    public func call(arguments: Arguments) async throws -> String {
        guard let position = Position(fen: fen) else {
            return "Invalid position FEN."
        }
        let candidate = arguments.moveSAN.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Move(san: candidate, position: position) != nil else {
            return "Illegal move '\(candidate)' in the current position."
        }

        let result = try await engine.evaluateVariation(fen: fen, moveSAN: candidate, depth: 10)
        let evalText = result.evaluation.displayString(for: position.sideToMove)
        let replyText = result.opponentBestReplySAN ?? "none"
        let lineText = result.continuationSAN.prefix(4).joined(separator: " ")

        return "After \(candidate): eval for \(position.sideToMove) is \(evalText); opponent's best reply is \(replyText) (continuation: \(lineText))."
    }
}
