import ChessKit
import ChessTrainerCore
import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    let controller: GameController

    // Game & Engine Difficulty State
    @State private var selectedColor: Piece.Color
    @State private var selectedPreset: DifficultyPreset
    @State private var useCustomSettings = false
    @State private var mode: DifficultyMode
    @State private var eloValue: Double
    @State private var skillLevel: Double
    @State private var depthCap: Int
    @State private var useDepthCap: Bool
    @State private var moveTimeMs: Double

    // AI Coach Provider State
    @State private var providerConfig: AIProviderConfig
    @State private var apiKeyInput: String = ""
    @State private var hasSavedKey: Bool = false
    @State private var fetchedModelsByKind: [AIProviderKind: [String]] = [:]
    @State private var isFetchingModels = false
    @State private var isTestingConnection = false
    @State private var statusBanner: (isError: Bool, message: String)?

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

        let aiCfg = controller.aiProviderConfig
        _providerConfig = State(initialValue: aiCfg)
        _hasSavedKey = State(initialValue: controller.hasSavedAPIKey(for: aiCfg.kind))
    }

    var body: some View {
        NavigationStack {
            Form {
                aiCoachSection
                gameAndDifficultySection
            }
            .formStyle(.grouped)
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    HStack(spacing: 12) {
                        Button("Save") {
                            saveProviderOnly()
                            controller.difficulty = resolvedDifficultyConfig
                            dismiss()
                        }
                        Button("New Game") {
                            saveProviderOnly()
                            controller.startNewGame(as: selectedColor, difficulty: resolvedDifficultyConfig)
                            dismiss()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 580)
        #endif
    }

    // MARK: - AI Coach Section

    @ViewBuilder
    private var aiCoachSection: some View {
        Section("AI Coach Model") {
            Picker("Provider", selection: $providerConfig.kind) {
                ForEach(AIProviderKind.allCases) { kind in
                    Text(kind.displayName).tag(kind)
                }
            }
            .onChange(of: providerConfig.kind) { _, newKind in
                apiKeyInput = ""
                hasSavedKey = controller.hasSavedAPIKey(for: newKind)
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

                modelEntryRow(
                    kind: .localOpenAICompatible,
                    modelBinding: $providerConfig.localModel
                )

            case .openAI:
                cloudProviderFields(
                    kind: .openAI,
                    modelBinding: $providerConfig.openAIModel,
                    consoleURL: AIProviderKind.openAI.consoleURL
                )

            case .anthropic:
                cloudProviderFields(
                    kind: .anthropic,
                    modelBinding: $providerConfig.anthropicModel,
                    consoleURL: AIProviderKind.anthropic.consoleURL
                )

            case .gemini:
                cloudProviderFields(
                    kind: .gemini,
                    modelBinding: $providerConfig.geminiModel,
                    consoleURL: AIProviderKind.gemini.consoleURL
                )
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

    @ViewBuilder
    private func cloudProviderFields(
        kind: AIProviderKind,
        modelBinding: Binding<String>,
        consoleURL: URL?
    ) -> some View {
        SecureField(
            hasSavedKey ? "API Key saved in Keychain (enter to replace)" : "Paste API Key",
            text: $apiKeyInput
        )
        #if os(iOS)
        .textInputAutocapitalization(.never)
        #endif
        .autocorrectionDisabled()

        HStack {
            if let consoleURL {
                Link("Get API Key", destination: consoleURL)
                    .font(.caption)
            }
            Spacer()
            if hasSavedKey {
                Button("Clear Saved Key", role: .destructive) {
                    controller.clearAPIKey(for: kind)
                    hasSavedKey = false
                    apiKeyInput = ""
                    statusBanner = (false, "Cleared saved key from Keychain.")
                }
                .font(.caption)
            }
        }

        modelEntryRow(kind: kind, modelBinding: modelBinding)
    }

    @ViewBuilder
    private func modelEntryRow(kind: AIProviderKind, modelBinding: Binding<String>) -> some View {
        let availableModels = availableModelList(for: kind, current: modelBinding.wrappedValue)

        HStack(spacing: 8) {
            TextField("Model ID", text: modelBinding)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()

            Menu("Choose") {
                ForEach(availableModels, id: \.self) { model in
                    Button {
                        modelBinding.wrappedValue = model
                    } label: {
                        if model == modelBinding.wrappedValue {
                            Label(model, systemImage: "checkmark")
                        } else {
                            Text(model)
                        }
                    }
                }
            }
            .fixedSize()

            Button {
                fetchModels(for: kind, modelBinding: modelBinding)
            } label: {
                if isFetchingModels {
                    ProgressView().controlSize(.small)
                } else {
                    Text("Fetch")
                }
            }
            .buttonStyle(.bordered)
            .disabled(isFetchingModels)
            .help("Fetch all available models from this provider")
        }
    }

    private func availableModelList(for kind: AIProviderKind, current: String) -> [String] {
        let fetched = fetchedModelsByKind[kind] ?? []
        let base = fetched.isEmpty ? kind.presetModels : fetched
        if !current.isEmpty, !base.contains(current) {
            return [current] + base
        }
        return base
    }

    // MARK: - Game & Difficulty Section

    @ViewBuilder
    private var gameAndDifficultySection: some View {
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

    private func saveProviderOnly() {
        do {
            try controller.updateAIProvider(providerConfig, apiKey: apiKeyInput)
            hasSavedKey = controller.hasSavedAPIKey(for: providerConfig.kind)
        } catch {
            statusBanner = (true, error.localizedDescription)
        }
    }

    private func fetchModels(for kind: AIProviderKind, modelBinding: Binding<String>) {
        isFetchingModels = true
        statusBanner = nil
        let key = apiKeyInput
        let url = providerConfig.localBaseURL
        Task {
            do {
                let models = try await controller.fetchAIProviderModels(for: kind, apiKey: key, baseURL: url)
                await MainActor.run {
                    isFetchingModels = false
                    fetchedModelsByKind[kind] = models
                    if let first = models.first, !models.contains(modelBinding.wrappedValue) {
                        modelBinding.wrappedValue = first
                    }
                    statusBanner = models.isEmpty
                        ? (true, "No models returned by \(kind.displayName).")
                        : (false, "Loaded \(models.count) model(s) from \(kind.displayName).")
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
        let key = apiKeyInput
        Task {
            let result = await controller.testAIProviderConnection(config: cfg, apiKey: key)
            await MainActor.run {
                isTestingConnection = false
                hasSavedKey = controller.hasSavedAPIKey(for: cfg.kind)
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
