import Foundation
import FoundationModels

public protocol HintExplaining: Sendable {
    var isModelAvailable: Bool { get }
    func generateHint(context: GroundedHintContext) async throws -> GraduatedHint
}

/// On-device Apple Foundation Models hint generator grounded on Stockfish + FeatureExtractor.
public final class FoundationModelsHintService: HintExplaining, @unchecked Sendable {
    private let engine: any ChessEngineProtocol

    public init(engine: any ChessEngineProtocol) {
        self.engine = engine
    }

    public var isModelAvailable: Bool {
        if #available(iOS 26.0, macOS 26.0, *) {
            return SystemLanguageModel.default.availability == .available
        }
        return false
    }

    public func generateHint(context: GroundedHintContext) async throws -> GraduatedHint {
        guard isModelAvailable else {
            return EvaluationConflictGuard.validate(
                explanation: HintPromptBuilder.buildPrompt(for: context),
                context: context
            )
        }

        let tool = EvaluateVariationTool(fen: context.analysis.fen, engine: engine)
        let session = LanguageModelSession(
            tools: [tool],
            instructions: HintPromptBuilder.systemInstructions
        )
        let prompt = HintPromptBuilder.buildPrompt(for: context)
        let response = try await session.respond(to: prompt)

        return EvaluationConflictGuard.validate(
            explanation: response.content,
            context: context
        )
    }
}
