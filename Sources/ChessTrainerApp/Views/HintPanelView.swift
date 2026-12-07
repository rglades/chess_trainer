import ChessTrainerCore
import SwiftUI

struct HintPanelView: View {
    let controller: GameController
    @Binding var isHintCollapsed: Bool
    var fillAvailableHeight: Bool = false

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
                    .accessibilityIdentifier("hintButton")
                }

                if let error = controller.hintError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("hintErrorLabel")
                }

                if let hint = controller.currentHint {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text("Level \(hint.level.rawValue): \(hint.level.title)")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.accentColor.opacity(0.15), in: Capsule())
                                .accessibilityIdentifier("hintLevelBadge")

                            if hint.level == .reveal || hint.wasOverriddenByGuard {
                                Text("Eval \(hint.engineEvalDisplay)")
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    isHintCollapsed.toggle()
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(isHintCollapsed ? "Show" : "Hide")
                                    Image(systemName: isHintCollapsed ? "chevron.down" : "chevron.up")
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.secondary.opacity(0.16), in: Capsule())
                                .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("hintToggleButton")
                            .accessibilityLabel(isHintCollapsed ? "Expand hint" : "Minimize hint")
                        }

                        if !isHintCollapsed {
                            ScrollView(.vertical) {
                                hintBody(hint)
                            }
                            .scrollBounceBehavior(.basedOnSize)
                            .frame(maxHeight: fillAvailableHeight ? .infinity : 220)
                        }
                    }
                    .padding(10)
                    .frame(maxHeight: (!isHintCollapsed && fillAvailableHeight) ? .infinity : nil, alignment: .top)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .frame(maxHeight: (controller.currentHint != nil && !isHintCollapsed && fillAvailableHeight) ? .infinity : nil, alignment: .top)
            .onChange(of: controller.currentHint) { _, newHint in
                if newHint != nil {
                    isHintCollapsed = false
                }
            }
        }
    }

    @ViewBuilder
    private func hintBody(_ hint: GraduatedHint) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let notice = hint.fallbackNotice {
                Label(notice, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("hintFallbackNoticeLabel")
            }

            if let bestMove = hint.bestMoveSAN {
                Text("Recommended: \(bestMove)")
                    .font(.subheadline.weight(.bold))
            }

            Text(hint.text)
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("hintTextLabel")
                .accessibilityValue(
                    ProcessInfo.processInfo.arguments.contains("-UITesting")
                        ? controller.currentHintAuditJSON
                        : ""
                )
        }
    }
}
