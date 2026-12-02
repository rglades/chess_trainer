import ChessKit
import ChessTrainerCore
import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    let controller: GameController

    @State private var selectedColor: Piece.Color
    @State private var selectedPreset: DifficultyPreset
    @State private var useCustomSettings = false
    @State private var mode: DifficultyMode
    @State private var eloValue: Double
    @State private var skillLevel: Double
    @State private var depthCap: Int
    @State private var useDepthCap: Bool
    @State private var moveTimeMs: Double

    init(controller: GameController) {
        self.controller = controller
        let cfg = controller.difficulty
        _selectedColor = State(initialValue: controller.playerColor)
        _selectedPreset = State(initialValue: cfg.preset ?? .intermediate)
        _useCustomSettings = State(initialValue: cfg.preset == nil)
        _mode = State(initialValue: cfg.mode)
        _eloValue = State(initialValue: Double(cfg.elo))
        _skillLevel = State(initialValue: Double(cfg.skillLevel))
        _depthCap = State(initialValue: cfg.depthCap ?? 8)
        _useDepthCap = State(initialValue: cfg.depthCap != nil)
        _moveTimeMs = State(initialValue: Double(cfg.moveTimeMs))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Play As") {
                    Picker("Color", selection: $selectedColor) {
                        Text("White").tag(Piece.Color.white)
                        Text("Black").tag(Piece.Color.black)
                    }
                    .pickerStyle(.segmented)
                }

                Section("Engine Strength") {
                    Toggle("Custom UCI Settings", isOn: $useCustomSettings)

                    if !useCustomSettings {
                        Picker("Preset", selection: $selectedPreset) {
                            ForEach(DifficultyPreset.allCases) { preset in
                                Text(preset.displayName).tag(preset)
                            }
                        }
                    } else {
                        Picker("Strength Mode", selection: $mode) {
                            Text("Elo Ladder").tag(DifficultyMode.elo)
                            Text("Skill Level").tag(DifficultyMode.skillLevel)
                        }
                        .pickerStyle(.segmented)

                        if mode == .elo {
                            VStack(alignment: .leading) {
                                Text("UCI Elo: \(Int(eloValue))")
                                    .font(.subheadline.monospacedDigit())
                                Slider(
                                    value: $eloValue,
                                    in: Double(DifficultyConfig.eloRange.lowerBound)...Double(DifficultyConfig.eloRange.upperBound),
                                    step: 25
                                )
                            }
                        } else {
                            VStack(alignment: .leading) {
                                Text("Skill Level: \(Int(skillLevel))")
                                    .font(.subheadline.monospacedDigit())
                                Slider(
                                    value: $skillLevel,
                                    in: Double(DifficultyConfig.skillLevelRange.lowerBound)...Double(DifficultyConfig.skillLevelRange.upperBound),
                                    step: 1
                                )
                            }
                            Toggle("Cap Search Depth", isOn: $useDepthCap)
                            if useDepthCap {
                                Stepper("Depth Cap: \(depthCap)", value: $depthCap, in: 1...20)
                            }
                        }

                        VStack(alignment: .leading) {
                            Text("Move Time: \(Int(moveTimeMs)) ms")
                                .font(.subheadline.monospacedDigit())
                            Slider(value: $moveTimeMs, in: 100...2500, step: 50)
                        }
                    }
                }
            }
            .navigationTitle("Game Settings")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start Game") {
                        let config: DifficultyConfig = if useCustomSettings {
                            DifficultyConfig(
                                preset: nil,
                                mode: mode,
                                elo: Int(eloValue),
                                skillLevel: Int(skillLevel),
                                depthCap: (mode == .skillLevel && useDepthCap) ? depthCap : nil,
                                moveTimeMs: Int(moveTimeMs)
                            )
                        } else {
                            selectedPreset.config
                        }
                        controller.startNewGame(as: selectedColor, difficulty: config)
                        dismiss()
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 380)
        #endif
    }
}
