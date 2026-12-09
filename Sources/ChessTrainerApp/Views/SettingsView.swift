import ChessKit
import ChessTrainerCore
import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    let controller: GameController

    // Appearance State
    @State private var appearance: AppearanceSettings

    // Engine Difficulty State
    @State private var selectedPreset: DifficultyPreset
    @State private var useCustomSettings = false
    @State private var mode: DifficultyMode
    @State private var eloValue: Double
    @State private var skillLevel: Double
    @State private var depthCap: Int
    @State private var useDepthCap: Bool
    @State private var moveTimeMs: Double

    // Coaching & Hints State
    @State private var coachingPreferences: CoachingPreferences

    // Local AI Coach State
    @State private var providerConfig: AIProviderConfig
    @State private var discoveredLocalModels: [String] = []
    @State private var isFetchingModels = false
    @State private var isTestingConnection = false
    @State private var statusBanner: (isError: Bool, message: String)?

    init(controller: GameController) {
        self.controller = controller
        _appearance = State(initialValue: controller.appearance)

        let cfg = controller.difficulty
        _selectedPreset = State(initialValue: cfg.preset ?? .level3)
        _useCustomSettings = State(initialValue: cfg.preset == nil)
        _mode = State(initialValue: cfg.mode)
        _eloValue = State(initialValue: Double(cfg.elo))
        _skillLevel = State(initialValue: Double(cfg.skillLevel))
        _depthCap = State(initialValue: cfg.depthCap ?? 8)
        _useDepthCap = State(initialValue: cfg.depthCap != nil)
        _moveTimeMs = State(initialValue: Double(cfg.moveTimeMs))
        _coachingPreferences = State(initialValue: controller.coachingPreferences)
        _providerConfig = State(initialValue: controller.aiProviderConfig)
    }

    var body: some View {
        NavigationStack {
            Form {
                appearanceSection
                coachingSection
                aiCoachSection
                engineDifficultySection
            }
            .formStyle(.grouped)
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        controller.appearance.colorScheme.applyToWindows()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        controller.updateAppearance(appearance)
                        controller.updateCoachingPreferences(coachingPreferences)
                        controller.updateDifficulty(resolvedDifficultyConfig)
                        controller.updateAIProvider(providerConfig)
                        appearance.colorScheme.applyToWindows()
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .preferredColorScheme(appearance.colorScheme.swiftUIScheme)
        .onChange(of: appearance.colorScheme) { _, newScheme in
            newScheme.applyToWindows()
        }
        .onDisappear {
            controller.appearance.colorScheme.applyToWindows()
        }
        #if os(macOS)
        .frame(minWidth: 500, minHeight: 580)
        #endif
    }

    // MARK: - Appearance Section

    @ViewBuilder
    private var appearanceSection: some View {
        Section("Appearance") {
            Picker("App Theme", selection: $appearance.colorScheme) {
                ForEach(ColorSchemePreference.allCases) { scheme in
                    Text(scheme.displayName).tag(scheme)
                }
            }
            .pickerStyle(.segmented)

            Picker("Board Theme", selection: $appearance.boardTheme) {
                ForEach(BoardTheme.allCases) { theme in
                    Text(theme.displayName).tag(theme)
                }
            }
            .accessibilityIdentifier("boardThemePicker")

            Picker("Piece Style", selection: $appearance.pieceStyle) {
                ForEach(PieceStyle.allCases) { style in
                    Text(style.displayName).tag(style)
                }
            }
            .accessibilityIdentifier("pieceStylePicker")

            // Live mini board + piece preview
            HStack(spacing: 12) {
                Text("Preview")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                HStack(spacing: 0) {
                    let previewPieces: [Piece] = [
                        Piece(.king, color: .white, square: .e1),
                        Piece(.queen, color: .white, square: .d1),
                        Piece(.knight, color: .black, square: .g8),
                        Piece(.rook, color: .black, square: .a8)
                    ]
                    let light = Color(
                        red: appearance.boardTheme.lightColorRGB.red,
                        green: appearance.boardTheme.lightColorRGB.green,
                        blue: appearance.boardTheme.lightColorRGB.blue
                    )
                    let dark = Color(
                        red: appearance.boardTheme.darkColorRGB.red,
                        green: appearance.boardTheme.darkColorRGB.green,
                        blue: appearance.boardTheme.darkColorRGB.blue
                    )
                    ForEach(Array(previewPieces.enumerated()), id: \.offset) { idx, piece in
                        ZStack {
                            Rectangle()
                                .fill(idx % 2 == 0 ? light : dark)
                            PieceGlyphView(piece: piece, style: appearance.pieceStyle, size: 34)
                        }
                        .frame(width: 36, height: 36)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.15), lineWidth: 1))
            }
        }
    }

    // MARK: - Coaching & Hints Section

    @ViewBuilder
    private var coachingSection: some View {
        Section("Coaching & Hints") {
            Toggle("Zen Mode (Hide Hints & Evals)", isOn: $coachingPreferences.zenMode)
                .accessibilityIdentifier("zenModeSettingsToggle")

            if !coachingPreferences.zenMode {
                Toggle("Enable Hints", isOn: $coachingPreferences.hintsEnabled)
                    .accessibilityIdentifier("hintsEnabledToggle")

                if coachingPreferences.hintsEnabled {
                    Toggle("Level 1: Hint", isOn: $coachingPreferences.level1Enabled)
                    Toggle("Level 2: Positional", isOn: $coachingPreferences.level2Enabled)
                    Toggle("Level 3: Reveal", isOn: $coachingPreferences.level3Enabled)
                    Toggle("Board Hint Overlays & Arrows", isOn: $coachingPreferences.showBoardOverlays)
                        .accessibilityIdentifier("boardOverlaysToggle")
                }
            }
        }
    }

    // MARK: - AI Coach Section

    @ViewBuilder
    private var aiCoachSection: some View {
        Section("AI Coach Model (100% Local)") {
            Picker("Provider", selection: $providerConfig.kind) {
                ForEach(AIProviderKind.allCases) { kind in
                    Text(kind.displayName).tag(kind)
                }
            }
            .accessibilityIdentifier("aiProviderPicker")
            .onChange(of: providerConfig.kind) { _, _ in
                statusBanner = nil
            }

            switch providerConfig.kind {
            case .appleOnDevice:
                HStack(spacing: 8) {
                    Image(systemName: "apple.intelligence")
                        .foregroundStyle(.tint)
                    Text("Uses Apple's on-device Foundation Models (free, private, offline).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

            case .localOpenAICompatible:
                TextField("Server Base URL", text: $providerConfig.localBaseURL)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    #endif
                    .autocorrectionDisabled()

                HStack(spacing: 8) {
                    Text("Quick Fill:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Ollama") {
                        providerConfig.localBaseURL = "http://localhost:11434/v1"
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Button("LM Studio") {
                        providerConfig.localBaseURL = "http://localhost:1234/v1"
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                let availableModels = availableLocalModels
                HStack(spacing: 8) {
                    TextField("Model ID", text: $providerConfig.localModel)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()

                    Menu("Choose") {
                        ForEach(availableModels, id: \.self) { model in
                            Button {
                                providerConfig.localModel = model
                            } label: {
                                if model == providerConfig.localModel {
                                    Label(model, systemImage: "checkmark")
                                } else {
                                    Text(model)
                                }
                            }
                        }
                    }
                    .fixedSize()

                    Button {
                        fetchLocalModels()
                    } label: {
                        if isFetchingModels {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("Fetch")
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(isFetchingModels)
                }
            }

            HStack {
                Button {
                    runConnectionTest()
                } label: {
                    HStack(spacing: 6) {
                        if isTestingConnection {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "bolt.horizontal.circle")
                        }
                        Text("Test Connection")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(isTestingConnection)

                Spacer()
            }

            if let banner = statusBanner {
                Text(banner.message)
                    .font(.caption)
                    .foregroundStyle(banner.isError ? .red : .green)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var availableLocalModels: [String] {
        let base = discoveredLocalModels.isEmpty ? AIProviderKind.localOpenAICompatible.presetModels : discoveredLocalModels
        if !providerConfig.localModel.isEmpty, !base.contains(providerConfig.localModel) {
            return [providerConfig.localModel] + base
        }
        return base
    }

    // MARK: - Engine Strength Section

    @ViewBuilder
    private var engineDifficultySection: some View {
        Section("Stockfish Strength") {
            Toggle("Custom UCI Settings", isOn: $useCustomSettings)
                .accessibilityIdentifier("customUCIToggle")

            if !useCustomSettings {
                Picker("Difficulty Level", selection: $selectedPreset) {
                    ForEach(DifficultyPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }
                .accessibilityIdentifier("difficultyLevelPicker")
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

    // MARK: - Helpers

    private var resolvedDifficultyConfig: DifficultyConfig {
        if useCustomSettings {
            return DifficultyConfig(
                preset: nil,
                mode: mode,
                elo: Int(eloValue),
                skillLevel: Int(skillLevel),
                depthCap: (mode == .skillLevel && useDepthCap) ? depthCap : nil,
                moveTimeMs: Int(moveTimeMs)
            )
        }
        return selectedPreset.config
    }

    private func fetchLocalModels() {
        isFetchingModels = true
        statusBanner = nil
        let url = providerConfig.localBaseURL
        Task {
            do {
                let models = try await controller.fetchLocalModels(baseURL: url)
                await MainActor.run {
                    isFetchingModels = false
                    discoveredLocalModels = models
                    if let first = models.first, !models.contains(providerConfig.localModel) {
                        providerConfig.localModel = first
                    }
                    statusBanner = models.isEmpty
                        ? (true, "No models returned by \(url).")
                        : (false, "Loaded \(models.count) local model(s).")
                }
            } catch {
                await MainActor.run {
                    isFetchingModels = false
                    statusBanner = (true, error.localizedDescription)
                }
            }
        }
    }

    private func runConnectionTest() {
        isTestingConnection = true
        statusBanner = nil
        let cfg = providerConfig
        Task {
            let result = await controller.testAIProviderConnection(config: cfg)
            await MainActor.run {
                isTestingConnection = false
                switch result {
                case let .success(message):
                    statusBanner = (false, message)
                case let .failure(error):
                    statusBanner = (true, error.localizedDescription)
                }
            }
        }
    }
}
