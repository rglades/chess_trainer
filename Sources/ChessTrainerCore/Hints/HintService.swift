import Foundation
import FoundationModels

@Generable(description: "A single concise Level 1 chess coaching hint.")
struct OnDeviceNudgeHint {
    @Guide(description: "One short sentence of 8 to 15 words naming the specific piece and its current square (such as 'your knight on b1' or 'your rook on f1') without revealing the destination square or exact move.")
    var hint: String

    var assembledText: String {
        hint.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

@Generable(description: "A Level 2 positional chess hint with a diagnosis and a critical-thinking question.")
struct OnDeviceIdeaHint {
    @Guide(description: "One or two direct sentences diagnosing the positional play using concrete piece and square notation, building on Level 1 without revealing the exact move or destination square.")
    var positionalDiagnosis: String

    @Guide(description: "One direct critical-thinking question ending with '?' asking how that piece can improve the position without naming the destination square.")
    var criticalThinkingQuestion: String

    var assembledText: String {
        let diagnosis = OnDeviceHintFormatting.ensureSentence(positionalDiagnosis, defaultEnding: ".")
        let question = OnDeviceHintFormatting.ensureSentence(criticalThinkingQuestion, defaultEnding: "?")
        return [diagnosis, question].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

@Generable(description: "A Level 3 chess hint revealing the best move and explaining why it is best.")
struct OnDeviceRevealHint {
    @Guide(description: "One clear opening sentence explicitly naming the best move in SAN notation and stating which piece moves from its origin square to its destination square.")
    var bestMoveReveal: String

    @Guide(description: "One or two concrete sentences explaining why this move is best using exact square notation and only verified facts from the prompt.")
    var positionalReasoning: String

    @Guide(description: "One concise sentence describing the follow-up plan or continuation.")
    var followUpPlan: String

    var assembledText: String {
        [
            OnDeviceHintFormatting.ensureSentence(bestMoveReveal, defaultEnding: "."),
            OnDeviceHintFormatting.ensureSentence(positionalReasoning, defaultEnding: "."),
            OnDeviceHintFormatting.ensureSentence(followUpPlan, defaultEnding: ".")
        ]
        .filter { !$0.isEmpty }
        .joined(separator: " ")
    }
}

private enum OnDeviceHintFormatting {
    static func ensureSentence(_ raw: String, defaultEnding: Character) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = text.first else { return "" }
        if first.isLowercase {
            text = first.uppercased() + text.dropFirst()
        }
        if let last = text.last, last != ".", last != "!", last != "?" {
            text.append(defaultEnding)
        }
        return text
    }
}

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
        let instructions = HintPromptBuilder.compactOnDeviceInstructions(for: context.level)
        let prompt = HintPromptBuilder.buildCompactOnDevicePrompt(for: context)

        do {
            let bestCandidate = try await generateBestDraft(
                model: model,
                instructions: instructions,
                prompt: prompt,
                context: context,
                structured: true
            )
            return EvaluationConflictGuard.validate(
                explanation: bestCandidate,
                context: context
            )
        } catch is LanguageModelSession.GenerationError {
            return await fallbackPlainOrDeterministic(
                model: model,
                instructions: instructions,
                prompt: prompt,
                context: context
            )
        } catch {
            if #available(iOS 27.0, macOS 27.0, *), error is LanguageModelError {
                return await fallbackPlainOrDeterministic(
                    model: model,
                    instructions: instructions,
                    prompt: prompt,
                    context: context
                )
            }
            if error.localizedDescription.localizedCaseInsensitiveContains("capability") {
                return await fallbackPlainOrDeterministic(
                    model: model,
                    instructions: instructions,
                    prompt: prompt,
                    context: context
                )
            }
            if isAssetUnavailableError(error) {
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
            if #available(iOS 27.0, macOS 27.0, *) {
                let variantLabel = SystemLanguageModel.default.variant.displayName
                return .success("Apple On-Device Foundation Models (\(variantLabel)): \(text)")
            }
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
        EvaluationConflictGuard.cohesiveGroundedFallback(for: context)
    }

    private func maxResponseTokens(for level: HintLevel) -> Int {
        switch level {
        case .nudge: 60
        case .idea: 150
        case .reveal: 230
        }
    }

    private func correctionPromptText(for context: GroundedHintContext, issues: [String]) -> String {
        let extraReminder: String = switch context.level {
        case .nudge:
            " Reply with ONLY ONE short sentence (8 to 15 words) naming the piece on its current square, without revealing \(context.analysis.bestMoveSAN)."
        case .idea:
            " Keep concrete piece and square notation, include a guiding question, and do NOT reveal \(context.analysis.bestMoveSAN)."
        case .reveal:
            " Explicitly name \(context.analysis.bestMoveSAN) and use ONLY verified facts from the prompt."
        }
        return """
        Your draft had accuracy or coaching issues: \(issues.joined(separator: "; ")).
        Rewrite the Level \(context.level.rawValue) hint in plain text using ONLY verified facts from the prompt.\(extraReminder)
        """
    }

    private func isAssetUnavailableError(_ error: Error) -> Bool {
        let nsError = error as NSError
        let description = error.localizedDescription
        return nsError.domain.contains("UnifiedAssetFramework")
            || description.contains("UnifiedAssetFramework")
            || description.contains("Model Catalog")
            || description.contains("underlying assets")
    }

    private func generateBestDraft(
        model: SystemLanguageModel,
        instructions: String,
        prompt: String,
        context: GroundedHintContext,
        structured: Bool
    ) async throws -> String {
        let temperatures: [Double] = [0.15, 0.35]
        var bestText = ""
        var bestScore = Int.min

        for temp in temperatures {
            let session = LanguageModelSession(
                model: model,
                tools: [],
                instructions: instructions
            )
            let candidate: String
            if structured {
                candidate = try await respondStructured(
                    session: session,
                    model: model,
                    prompt: prompt,
                    level: context.level,
                    temperature: temp
                )
            } else {
                let options = GenerationOptions(
                    samplingMode: nil,
                    temperature: temp,
                    maximumResponseTokens: maxResponseTokens(for: context.level)
                )
                candidate = try await session.respond(to: prompt, options: options).content
            }

            let score = EvaluationConflictGuard.scoreCandidate(candidate, context: context)
            if score > bestScore {
                bestScore = score
                bestText = candidate
            }

            // For Level 1, a crisp, guard-clean first draft can return immediately without a second pass.
            if context.level == .nudge, score >= 70 {
                return candidate
            }
        }

        // If neither draft passed the guard cleanly, run one targeted correction pass on a fresh session.
        if bestScore < 0 {
            let issues = EvaluationConflictGuard.detectRetryableIssues(explanation: bestText, context: context)
            let correctionPrompt = prompt + "\n\n" + correctionPromptText(for: context, issues: issues)
            let session = LanguageModelSession(
                model: model,
                tools: [],
                instructions: instructions
            )
            let repaired: String
            if structured {
                repaired = try await respondStructured(
                    session: session,
                    model: model,
                    prompt: correctionPrompt,
                    level: context.level,
                    temperature: 0.2
                )
            } else {
                let options = GenerationOptions(
                    samplingMode: nil,
                    temperature: 0.2,
                    maximumResponseTokens: maxResponseTokens(for: context.level)
                )
                repaired = try await session.respond(to: correctionPrompt, options: options).content
            }
            if EvaluationConflictGuard.scoreCandidate(repaired, context: context) > bestScore {
                bestText = repaired
            }
        }

        return bestText
    }

    private func fallbackPlainOrDeterministic(
        model: SystemLanguageModel,
        instructions: String,
        prompt: String,
        context: GroundedHintContext
    ) async -> GraduatedHint {
        do {
            let candidate = try await generateBestDraft(
                model: model,
                instructions: instructions,
                prompt: prompt,
                context: context,
                structured: false
            )
            return EvaluationConflictGuard.validate(
                explanation: candidate,
                context: context
            )
        } catch {
            let notice = isAssetUnavailableError(error)
                ? "Apple Intelligence model disconnected — showing basic board hint."
                : "AI model unavailable for this position — showing basic board hint."
            return EvaluationConflictGuard.validate(
                explanation: deterministicFallback(for: context),
                context: context,
                fallbackNotice: notice
            )
        }
    }

    private func respondStructured(
        session: LanguageModelSession,
        model: SystemLanguageModel,
        prompt: String,
        level: HintLevel,
        temperature: Double = 0.2
    ) async throws -> String {
        let maxTokens = maxResponseTokens(for: level)
        let options = GenerationOptions(
            samplingMode: nil,
            temperature: temperature,
            maximumResponseTokens: maxTokens
        )

        if #available(iOS 27.0, macOS 27.0, *) {
            let supportsGuided = model.capabilities.contains(.guidedGeneration)
            let supportsReasoning = model.capabilities.contains(.reasoning)

            if !supportsGuided {
                return try await session.respond(to: prompt, options: options).content
            }

            if supportsReasoning {
                let reasoning: ContextOptions.ReasoningLevel = (level == .nudge) ? .light : .moderate
                let contextOptions = ContextOptions(includeSchemaInPrompt: true, reasoningLevel: reasoning)

                switch level {
                case .nudge:
                    return try await session.respond(
                        to: prompt,
                        generating: OnDeviceNudgeHint.self,
                        options: options,
                        contextOptions: contextOptions
                    ).content.assembledText
                case .idea:
                    return try await session.respond(
                        to: prompt,
                        generating: OnDeviceIdeaHint.self,
                        options: options,
                        contextOptions: contextOptions
                    ).content.assembledText
                case .reveal:
                    return try await session.respond(
                        to: prompt,
                        generating: OnDeviceRevealHint.self,
                        options: options,
                        contextOptions: contextOptions
                    ).content.assembledText
                }
            }
        }

        switch level {
        case .nudge:
            return try await session.respond(
                to: prompt,
                generating: OnDeviceNudgeHint.self,
                options: options
            ).content.assembledText
        case .idea:
            return try await session.respond(
                to: prompt,
                generating: OnDeviceIdeaHint.self,
                options: options
            ).content.assembledText
        case .reveal:
            return try await session.respond(
                to: prompt,
                generating: OnDeviceRevealHint.self,
                options: options
            ).content.assembledText
        }
    }
}
