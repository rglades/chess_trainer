import ChessTrainerCore
import SwiftUI

struct MoveHistoryView: View {
    let controller: GameController
    @Binding var showSettings: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Status & Opening Banner
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(controller.statusMessage)
                        .font(.headline)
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

            // Move List
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(movePairs, id: \.number) { pair in
                            HStack(spacing: 8) {
                                Text("\(pair.number).")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 28, alignment: .trailing)

                                Text(pair.white)
                                    .font(.body.monospaced())
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                Text(pair.black ?? "")
                                    .font(.body.monospaced())
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .id(pair.number)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .onChange(of: controller.sanHistory.count) { _, _ in
                    if let lastNumber = movePairs.last?.number {
                        withAnimation {
                            proxy.scrollTo(lastNumber, anchor: .bottom)
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity)

            HintPanelView(controller: controller)

            Divider()

            // Controls
            HStack(spacing: 8) {
                Button {
                    controller.startNewGame()
                } label: {
                    Label("New", systemImage: "plus.circle")
                }

                Button {
                    controller.undoMove()
                } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                }
                .disabled(!controller.canUndo)

                Button {
                    controller.flipBoard()
                } label: {
                    Label("Flip", systemImage: "arrow.up.arrow.down")
                }

                Button {
                    showSettings = true
                } label: {
                    Label("Settings", systemImage: "slider.horizontal.3")
                }

                Spacer()

                Button(role: .destructive) {
                    controller.resign()
                } label: {
                    Text("Resign")
                }
                .disabled(controller.isGameOver)
            }
            .buttonStyle(.bordered)
            .labelStyle(.iconOnly)
        }
    }

    private struct MovePair {
        let number: Int
        let white: String
        let black: String?
    }

    private var movePairs: [MovePair] {
        let moves = controller.sanHistory
        var pairs: [MovePair] = []
        var index = 0
        while index < moves.count {
            let moveNum = (index / 2) + 1
            let white = moves[index]
            let black = (index + 1 < moves.count) ? moves[index + 1] : nil
            pairs.append(MovePair(number: moveNum, white: white, black: black))
            index += 2
        }
        return pairs
    }
}
