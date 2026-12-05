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
                explanation: deterministicFallback(for: context),
                context: context,
                fallbackNotice: "AI model disconnected — showing basic board hint."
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
                    context: context,
                    fallbackNotice: "AI model unavailable for this position — showing basic board hint."
                )
            }
        } catch {
            // On iOS Simulator or devices whose on-device model assets aren't downloaded yet
            // (e.g., com.apple.UnifiedAssetFramework Code=5000), fall back to a grounded hint
            // and notify the user that the AI model is disconnected.
            let nsError = error as NSError
            let description = error.localizedDescription
            let isAssetError = nsError.domain.contains("UnifiedAssetFramework")
                || description.contains("UnifiedAssetFramework")
                || description.contains("Model Catalog")
                || description.contains("underlying assets")
            if isAssetError {
                return EvaluationConflictGuard.validate(
                    explanation: deterministicFallback(for: context),
                    context: context,
                    fallbackNotice: "Apple Intelligence model disconnected — showing basic board hint."
                )
            }
            throw error
        }
    }

    public func testConnection() async -> Result<String, Error> {
        guard isModelAvailable else {
            return .failure(NSError(
                domain: "ChessTrainer.FoundationModels",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Apple On-Device Foundation Models is unavailable on this device."]
            ))
        }
        do {
            let model = SystemLanguageModel(
                useCase: .general,
                guardrails: .permissiveContentTransformations
            )
            let session = LanguageModelSession(model: model)
            let response = try await session.respond(to: "Reply with exactly: Connected!")
            let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            return .success("Apple On-Device Foundation Models: \(text)")
        } catch {
            return .failure(NSError(
                domain: "ChessTrainer.FoundationModels",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Apple Intelligence model is disconnected (\(error.localizedDescription))."]
            ))
        }
    }

    public func deterministicFallback(for context: GroundedHintContext) -> String {
        let evalDisplay = context.analysis.evaluation.displayString(for: context.sideToMove)
        let motifs = context.features.tacticalMotifs.isEmpty
            ? "piece activity and central control"
            : context.features.tacticalMotifs.joined(separator: ", ")
        let topCard = HintPromptBuilder.selectCoachingCards(for: context).first

        switch context.level {
        case .nudge:
            if let topCard {
                return "Focus on \(motifs)—\(topCard.moveGuidance)"
            }
            return "Pay close attention to \(motifs) in this position."
        case .idea:
            if let topCard {
                return "\(topCard.positionalInsight) \(topCard.moveGuidance) (eval \(evalDisplay))."
            }
            return "The key priority in this position is improving \(motifs) while keeping your pieces coordinated (\(evalDisplay))."
        case .reveal:
            let pv = context.analysis.principalVariationSAN.prefix(4).joined(separator: " ")
            if let topCard {
                return "\(context.analysis.bestMoveSAN) is the best move here (\(evalDisplay)), focusing on \(motifs) with the natural follow-up \(pv). \(topCard.positionalInsight)"
            }
            return "\(context.analysis.bestMoveSAN) is the best move here (\(evalDisplay)), focusing on \(motifs) with the natural follow-up \(pv)."
        }
    }
}
