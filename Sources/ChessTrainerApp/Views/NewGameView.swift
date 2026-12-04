import ChessTrainerCore
import SwiftUI

struct NewGameView: View {
    @Environment(\.dismiss) private var dismiss
    let controller: GameController

    @State private var colorChoice: PlayerColorChoice
    @State private var selectedLevel: DifficultyPreset

    init(controller: GameController) {
        self.controller = controller
        _colorChoice = State(initialValue: controller.appearance.preferredColorChoice)
        _selectedLevel = State(initialValue: controller.difficulty.preset ?? .level3)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Play As") {
                    Picker("Side", selection: $colorChoice) {
                        ForEach(PlayerColorChoice.allCases) { choice in
                            Text(choice.displayName).tag(choice)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Stockfish Strength") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        ForEach(DifficultyPreset.allCases) { preset in
                            let isSelected = preset == selectedLevel
                            Button {
                                selectedLevel = preset
                            } label: {
                                VStack(spacing: 2) {
                                    Text("\(preset.levelNumber)")
                                        .font(.headline.monospacedDigit())
                                    Text("~\(preset.approximateElo)")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(isSelected ? AnyShapeStyle(.white.opacity(0.9)) : AnyShapeStyle(.secondary))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(isSelected ? Color.accentColor : Color.secondary.opacity(0.15))
                                )
                                .foregroundStyle(isSelected ? Color.white : Color.primary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("levelButton_\(preset.levelNumber)")
                        }
                    }
                    .padding(.vertical, 4)

                    Text("Selected: \(selectedLevel.displayName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("New Game")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start Game") {
                        controller.startNewGame(
                            colorChoice: colorChoice,
                            difficulty: selectedLevel.config
                        )
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 330)
        #endif
    }
}
