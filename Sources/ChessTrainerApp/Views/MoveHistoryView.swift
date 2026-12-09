import ChessTrainerCore
import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct MoveHistoryView: View {
    let controller: GameController
    @Binding var showSettings: Bool
    @Binding var showNewGame: Bool
    var isWideLayout: Bool = false

    @State private var isHintCollapsed = false
    @State private var isPreparingExternalAI = false
    @State private var copiedFeedback = false
    @State private var showResignConfirmation = false

    private var isHintExpanded: Bool {
        let canShow = controller.isReviewingHistory
            ? (controller.displayedHint != nil)
            : (controller.shouldShowHintsUI && controller.currentHint != nil)
        return canShow && !isHintCollapsed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Status & Opening Banner
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    if let reviewPly = controller.reviewPlyIndex {
                        Text(reviewPly == 0 ? "Reviewing Starting Position" : "Reviewing Move \(reviewPly)")
                            .font(.headline)
                            .foregroundStyle(.orange)
                    } else {
                        Text(controller.statusMessage)
                            .font(.headline)
                            .accessibilityIdentifier("statusMessageLabel")
                            .accessibilityValue(
                                ProcessInfo.processInfo.arguments.contains("-UITesting")
                                    ? controller.legalMovesUCI.joined(separator: ",")
                                    : ""
                            )
                    }
                    Spacer()
                    if controller.isReviewingHistory {
                        HStack(spacing: 6) {
                            Button {
                                controller.stepReview(delta: -1)
                            } label: {
                                Image(systemName: "chevron.left")
                            }
                            .disabled(!controller.canStepReviewBackward)

                            Button {
                                controller.stepReview(delta: 1)
                            } label: {
                                Image(systemName: "chevron.right")
                            }
                            .disabled(!controller.canStepReviewForward)

                            Button("Live") {
                                controller.exitReviewMode()
                            }
                            .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    } else if controller.isEngineThinking {
                        ProgressView()
                            .controlSize(.small)
                    }
                }

                HStack {
                    Text(controller.displayedOpening?.displayTitle ?? "Starting Position")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(controller.difficulty.summary)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            // Balance Meter + Move List (kept visible during history review so user can tap across moves)
            if isWideLayout || controller.isReviewingHistory || !isHintExpanded {
                HStack(alignment: .top, spacing: 10) {
                    if !controller.isZenMode {
                        EvalBarView(
                            evaluation: controller.displayedEvaluation,
                            isFlipped: controller.isFlipped
                        )
                    }

                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 5) {
                                ForEach(movePairs, id: \.number) { pair in
                                    HStack(spacing: 6) {
                                        Text("\(pair.number).")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                            .frame(width: 24, alignment: .trailing)

                                        moveCell(pair.white)
                                            .frame(maxWidth: .infinity, alignment: .leading)

                                        if let black = pair.black {
                                            moveCell(black)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        } else {
                                            Spacer()
                                                .frame(maxWidth: .infinity)
                                        }
                                    }
                                    .id(pair.number)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .onChange(of: controller.moveRecords.count) { _, _ in
                            if let lastNumber = movePairs.last?.number {
                                withAnimation {
                                    proxy.scrollTo(lastNumber, anchor: .bottom)
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }

            HintPanelView(
                controller: controller,
                isHintCollapsed: $isHintCollapsed,
                fillAvailableHeight: !isWideLayout
            )

            Divider()

            // Controls
            HStack(spacing: 8) {
                Button {
                    showNewGame = true
                } label: {
                    Label("New", systemImage: "plus.circle")
                }
                .accessibilityIdentifier("newGameButton")

                Button {
                    controller.undoMove()
                } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                }
                .disabled(!controller.canUndo)
                .accessibilityIdentifier("undoButton")

                Button {
                    controller.flipBoard()
                } label: {
                    Label("Flip", systemImage: "arrow.up.arrow.down")
                }
                .accessibilityIdentifier("flipButton")

                Button {
                    showSettings = true
                } label: {
                    Label("Settings", systemImage: "slider.horizontal.3")
                }
                .accessibilityIdentifier("settingsButton")

                Spacer()

                moreActionsMenu
            }
            .buttonStyle(.bordered)
            .labelStyle(.iconOnly)
        }
        .alert("Resign Game?", isPresented: $showResignConfirmation) {
            Button("Resign", role: .destructive) {
                controller.resign()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Are you sure you want to resign the current game?")
        }
    }

    private var moreActionsMenu: some View {
        Menu {
            Button {
                controller.toggleZenMode()
            } label: {
                Label(
                    controller.isZenMode ? "Exit Zen Mode" : "Zen Mode",
                    systemImage: controller.isZenMode ? "leaf.fill" : "leaf"
                )
            }
            .accessibilityIdentifier("zenModeButton")

            Button {
                Task { await copyExternalPromptOnly() }
            } label: {
                Label(
                    copiedFeedback ? "Copied AI Prompt" : "Copy AI Coaching Prompt",
                    systemImage: copiedFeedback ? "checkmark" : "doc.on.doc"
                )
            }
            .disabled(isPreparingExternalAI)
            .accessibilityIdentifier("copyCoachPromptButton")

            Divider()

            Button(role: .destructive) {
                showResignConfirmation = true
            } label: {
                Label("Resign Game", systemImage: "flag")
            }
            .disabled(controller.isGameOver)
            .accessibilityIdentifier("resignButton")
        } label: {
            Label(
                copiedFeedback ? "Copied Prompt" : "More",
                systemImage: isPreparingExternalAI
                    ? "hourglass"
                    : (copiedFeedback ? "checkmark" : "ellipsis")
            )
        }
        .help("More actions")
        .accessibilityIdentifier("moreActionsMenu")
    }

    private func copyExternalPromptOnly() async {
        isPreparingExternalAI = true
        defer { isPreparingExternalAI = false }

        let prompt = await controller.buildExternalCoachPrompt(question: nil)
        copyToClipboard(prompt)
        flashCopiedFeedback()
    }

    private func copyToClipboard(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }

    private func flashCopiedFeedback() {
        copiedFeedback = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            copiedFeedback = false
        }
    }

    @ViewBuilder
    private func moveCell(_ record: MoveRecord) -> some View {
        let targetPly = record.id + 1
        let isSelected = controller.reviewPlyIndex == targetPly
        Button {
            if isSelected {
                controller.exitReviewMode()
            } else {
                controller.selectReviewPly(targetPly)
            }
        } label: {
            HStack(spacing: 4) {
                Text(record.san)
                    .font(.callout.monospaced())
                if !controller.isZenMode {
                    if record.hasSavedHints {
                        Image(systemName: "lightbulb.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.yellow)
                    }
                    if let eval = record.evaluation {
                        Text(eval.shortDisplayString)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(evalColor(for: eval))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                    }
                }
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(
                isSelected ? Color.accentColor.opacity(0.22) : Color.clear,
                in: RoundedRectangle(cornerRadius: 5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("moveCell_\(targetPly)")
    }

    private func evalColor(for eval: EngineEvaluation) -> Color {
        switch eval {
        case let .centipawns(cp):
            if cp >= 80 { return .green }
            if cp <= -80 { return .red }
            return .secondary
        case let .mate(moves):
            return moves >= 0 ? .green : .red
        }
    }

    private struct MovePair {
        let number: Int
        let white: MoveRecord
        let black: MoveRecord?
    }

    private var movePairs: [MovePair] {
        let records = controller.moveRecords
        var pairs: [MovePair] = []
        var index = 0
        while index < records.count {
            let moveNum = (index / 2) + 1
            let white = records[index]
            let black = (index + 1 < records.count) ? records[index + 1] : nil
            pairs.append(MovePair(number: moveNum, white: white, black: black))
            index += 2
        }
        return pairs
    }
}
