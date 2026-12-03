import ChessTrainerCore
import SwiftUI

struct HintPanelView: View {
    let controller: GameController

    var body: some View {
        // Hide the hint button completely on unsupported devices (SystemLanguageModel.default.availability != .available).
        if controller.isHintAvailable {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Button {
                        Task {
                            await controller.requestNextHint()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if controller.isGeneratingHint {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "lightbulb.fill")
                            }
                            Text(controller.nextHintButtonTitle)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(controller.isGameOver || controller.isGeneratingHint || !controller.hasMoreHints)
                }

                if let error = controller.hintError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                if let hint = controller.currentHint {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Level \(hint.level.rawValue): \(hint.level.title)")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.accentColor.opacity(0.15), in: Capsule())

                            Spacer()

                            if hint.level == .reveal || hint.wasOverriddenByGuard {
                                Text("Eval \(hint.engineEvalDisplay)")
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if let bestMove = hint.bestMoveSAN {
                            Text("Recommended: \(bestMove)")
                                .font(.subheadline.weight(.bold))
                        }

                        Text(hint.text)
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }
}
