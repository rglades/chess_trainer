import Foundation
import FoundationModels

@Generable(description: "Concise classical chess principle and Socratic teaching question building on a verified board sentence.")
struct OnDeviceIdeaHint {
    @Guide(description: "One short sentence of 10 to 18 words teaching the core classical strategic principle without inventing any board squares.")
    var guidingPrinciple: String

    @Guide(description: "One pointed critical-thinking question of 10 to 18 words ending with '?' asking how the focus piece can solve the problem, without naming the destination square or exact move.")
    var teachingQuestion: String

    var assembledText: String {
        var principle = OnDeviceHintFormatting.ensureSentence(guidingPrinciple, defaultEnding: ".")
        if principle.hasSuffix("?") {
            principle = String(principle.dropLast()) + "."
        }
        let question = OnDeviceHintFormatting.ensureSentence(teachingQuestion, defaultEnding: "?")
        return [principle, question].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

@Generable(description: "Concise explanation of why the revealed chess move works strategically and tactically.")
struct OnDeviceRevealHint {
    @Guide(description: "One or two crisp sentences of 18 to 35 words explaining why this move works using only verified facts from the brief, without listing future follow-up moves.")
    var whyItWorks: String

    var assembledText: String {
        OnDeviceHintFormatting.ensureSentence(whyItWorks, defaultEnding: ".")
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
            #if compiler(>=6.4)
            if #available(iOS 27.0, macOS 27.0, *), error is LanguageModelError {
                return await fallbackPlainOrDeterministic(
                    model: model,
                    instructions: instructions,
                    prompt: prompt,
                    context: context
                )
            }
            #endif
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
            #if compiler(>=6.4)
            if #available(iOS 27.0, macOS 27.0, *) {
                let variantLabel = SystemLanguageModel.default.variant.displayName
                return .success("Apple On-Device Foundation Models (\(variantLabel)): \(text)")
            }
            #endif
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
        case .idea: 95
        case .reveal: 120
        }
    }

    private func correctionPromptText(for context: GroundedHintContext, issues: [String]) -> String {
        let extraReminder: String = switch context.level {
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
            let rawCandidate: String
            if structured {
                rawCandidate = try await respondStructured(
                    session: session,
                    model: model,
                    prompt: prompt,
                    level: context.level,
                    temperature: temp
                )
            } else {
                let options = GenerationOptions(
                    temperature: temp,
                    maximumResponseTokens: maxResponseTokens(for: context.level)
                )
                rawCandidate = try await session.respond(to: prompt, options: options).content
            }

            let candidate = assembleHybridHint(llmPart: rawCandidate, context: context)
            let score = EvaluationConflictGuard.scoreCandidate(candidate, context: context)
            if score > bestScore {
                bestScore = score
                bestText = candidate
            }
            if score >= 60 {
                break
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
            let rawRepaired: String
            if structured {
                rawRepaired = try await respondStructured(
                    session: session,
                    model: model,
                    prompt: correctionPrompt,
                    level: context.level,
                    temperature: 0.2
                )
            } else {
                let options = GenerationOptions(
                    temperature: 0.2,
                    maximumResponseTokens: maxResponseTokens(for: context.level)
                )
                rawRepaired = try await session.respond(to: correctionPrompt, options: options).content
            }
            let repaired = assembleHybridHint(llmPart: rawRepaired, context: context)
            if EvaluationConflictGuard.scoreCandidate(repaired, context: context) > bestScore {
                bestText = repaired
            }
        }

        return bestText
    }

    private func assembleHybridHint(llmPart: String, context: GroundedHintContext) -> String {
        let trimmedLLM = llmPart.trimmingCharacters(in: .whitespacesAndNewlines)
        switch context.level {
        case .idea:
            let lead = HintPromptBuilder.verifiedLevel2BoardLead(for: context)
            if trimmedLLM.isEmpty { return lead }
            if trimmedLLM.lowercased().hasPrefix(lead.lowercased()) {
                return trimmedLLM
            }
            return "\(lead) \(trimmedLLM)"
        case .reveal:
            let lead = HintPromptBuilder.verifiedLevel3MoveLead(for: context)
            if trimmedLLM.isEmpty { return lead }
            if trimmedLLM.lowercased().hasPrefix("play \(context.analysis.bestMoveSAN.lowercased())") {
                return trimmedLLM
            }
            return "\(lead) \(trimmedLLM)"
        }
    }

    private func fallbackPlainOrDeterministic(
        model: SystemLanguageModel,
        instructions: String,
        prompt: String,
        context: GroundedHintContext
    ) async -> GraduatedHint {
        do {
            let session = LanguageModelSession(
                model: model,
                tools: [],
                instructions: instructions
            )
            let options = GenerationOptions(
                temperature: 0.2,
                maximumResponseTokens: maxResponseTokens(for: context.level)
            )
            let rawCandidate = try await session.respond(to: prompt, options: options).content
            let candidate = assembleHybridHint(llmPart: rawCandidate, context: context)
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
            temperature: temperature,
            maximumResponseTokens: maxTokens
        )

        #if compiler(>=6.4)
        if #available(iOS 27.0, macOS 27.0, *) {
            let supportsGuided = model.capabilities.contains(.guidedGeneration)
            let supportsReasoning = model.capabilities.contains(.reasoning)

            if !supportsGuided {
                return try await session.respond(to: prompt, options: options).content
            }

            if supportsReasoning {
                let contextOptions = ContextOptions(includeSchemaInPrompt: true, reasoningLevel: .moderate)

                switch level {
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
        #endif

        switch level {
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
