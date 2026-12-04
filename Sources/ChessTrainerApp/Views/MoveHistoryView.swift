import ChessTrainerCore
import SwiftUI

struct MoveHistoryView: View {
    let controller: GameController
    @Binding var showSettings: Bool
    @Binding var showNewGame: Bool
    var isWideLayout: Bool = false

    @State private var isHintCollapsed = false

    private var isHintExpanded: Bool {
        controller.isHintAvailable && controller.currentHint != nil && !isHintCollapsed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Status & Opening Banner
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(controller.statusMessage)
                        .font(.headline)
                        .accessibilityIdentifier("statusMessageLabel")
                        .accessibilityValue(
                            ProcessInfo.processInfo.arguments.contains("-UITesting")
                                ? controller.legalMovesUCI.joined(separator: ",")
                                : ""
                        )
                    Spacer()
                    if controller.isEngineThinking {
                        ProgressView()
                            .controlSize(.small)
                    }
                }

                HStack {
                    Text(controller.currentOpening?.displayTitle ?? "Starting Position")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(controller.difficulty.summary)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            // Balance Meter + Move List (temporarily tucked away on compact portrait while a hint is expanded so the hint fills the bottom half cleanly)
            if isWideLayout || !isHintExpanded {
                HStack(alignment: .top, spacing: 10) {
                    EvalBarView(
                        evaluation: controller.currentEvaluation,
                        isFlipped: controller.isFlipped
                    )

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

                Button(role: .destructive) {
                    controller.resign()
                } label: {
                    Text("Resign")
                }
                .disabled(controller.isGameOver)
                .accessibilityIdentifier("resignButton")
            }
            .buttonStyle(.bordered)
            .labelStyle(.iconOnly)
        }
    }

    @ViewBuilder
    private func moveCell(_ record: MoveRecord) -> some View {
        HStack(spacing: 4) {
            Text(record.san)
                .font(.callout.monospaced())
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
