import ChessTrainerCore
import SwiftUI

struct HintPanelView: View {
    let controller: GameController
    @Binding var isHintCollapsed: Bool
    var fillAvailableHeight: Bool = false

    var body: some View {
        let showReviewCard = controller.isReviewingHistory && controller.displayedHint != nil
        let showLiveUI = !controller.isReviewingHistory && controller.shouldShowHintsUI

        if showReviewCard || showLiveUI {
            VStack(alignment: .leading, spacing: 10) {
                if showLiveUI {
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
                }

                if let hint = controller.displayedHint {
                    VStack(alignment: .leading, spacing: 6) {
                        let savedHints = controller.displayedHintsForActivePly
                        HStack(spacing: 6) {
                            Text(savedHints.count > 1 ? "L\(hint.level.rawValue): \(hint.level.title)" : "Level \(hint.level.rawValue): \(hint.level.title)")
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                                .fixedSize()
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.accentColor.opacity(0.15), in: Capsule())
                                .accessibilityIdentifier("hintLevelBadge")

                            if hint.level == .reveal || hint.wasOverriddenByGuard {
                                Text("Eval \(hint.engineEvalDisplay)")
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .fixedSize()
                            }

                            if savedHints.count > 1 {
                                HStack(spacing: 4) {
                                    ForEach(savedHints, id: \.level) { saved in
                                        Button("L\(saved.level.rawValue)") {
                                            controller.selectReviewHintLevel(saved.level)
                                        }
                                        .font(.caption2.weight(.semibold))
                                        .lineLimit(1)
                                        .fixedSize()
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(
                                            saved.level == hint.level ? Color.accentColor.opacity(0.28) : Color.secondary.opacity(0.14),
                                            in: Capsule()
                                        )
                                        .buttonStyle(.plain)
                                    }
                                }
                            }

                            Spacer(minLength: 4)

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
                                .lineLimit(1)
                                .fixedSize()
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
                            .frame(maxHeight: (fillAvailableHeight && !controller.isReviewingHistory) ? .infinity : 220)
                        }
                    }
                    .padding(10)
                    .frame(maxHeight: (!isHintCollapsed && fillAvailableHeight && !controller.isReviewingHistory) ? .infinity : nil, alignment: .top)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .frame(maxHeight: (controller.displayedHint != nil && !isHintCollapsed && fillAvailableHeight && !controller.isReviewingHistory) ? .infinity : nil, alignment: .top)
            .onChange(of: controller.displayedHint) { _, newHint in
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
