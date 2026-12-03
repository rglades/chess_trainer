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

        let model = SystemLanguageModel(
            useCase: .general,
            guardrails: .permissiveContentTransformations
        )
        let tool = EvaluateVariationTool(fen: context.analysis.fen, engine: engine)
        let prompt = HintPromptBuilder.buildPrompt(for: context)

        do {
            let session = LanguageModelSession(
                model: model,
                tools: [tool],
                instructions: HintPromptBuilder.systemInstructions
            )
            let response = try await session.respond(to: prompt)
            return EvaluationConflictGuard.validate(
                explanation: response.content,
                context: context
            )
        } catch LanguageModelSession.GenerationError.guardrailViolation {
            // Retry once without tools in case tool schema/output triggered the safety classifier.
            do {
                let simpleSession = LanguageModelSession(
                    model: model,
                    instructions: HintPromptBuilder.systemInstructions
                )
                let response = try await simpleSession.respond(to: prompt)
                return EvaluationConflictGuard.validate(
                    explanation: response.content,
                    context: context
                )
            } catch LanguageModelSession.GenerationError.guardrailViolation {
                // Fall back to a deterministic grounded explanation so the user never sees a safety error.
                let fallbackText = deterministicFallback(for: context)
                return EvaluationConflictGuard.validate(
                    explanation: fallbackText,
                    context: context
                )
            }
        }
    }

    private func deterministicFallback(for context: GroundedHintContext) -> String {
        let evalDisplay = context.analysis.evaluation.displayString(for: context.sideToMove)
        let motifs = context.features.tacticalMotifs.isEmpty
            ? "piece activity and central control"
            : context.features.tacticalMotifs.joined(separator: ", ")

        switch context.level {
        case .nudge:
            return "Pay close attention to \(motifs) in this position."
        case .idea:
            return "The key priority in this position is improving \(motifs) while keeping your pieces coordinated (\(evalDisplay))."
        case .reveal:
            let pv = context.analysis.principalVariationSAN.prefix(4).joined(separator: " ")
            return "\(context.analysis.bestMoveSAN) is the best move here (\(evalDisplay)), focusing on \(motifs) with the natural follow-up \(pv)."
        }
    }
}
