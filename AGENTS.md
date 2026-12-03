# Chess Trainer (`chess_trainer`)

Cross-platform SwiftUI + Swift Package Manager chess training app (iOS 26+ / macOS 26+) where **Stockfish** calculates moves and **Apple Foundation Models** explains them using grounded position facts and graduated hints.

## Architecture
- **`Sources/ChessTrainerCore/Engine/`**: `StockfishService` actor wrapping `ChessKitEngine.Engine(type: .stockfish)` with `DifficultyConfig` (`UCI_LimitStrength` + `UCI_Elo` 1320–3190, `Skill Level` 0–20 with depth/time caps) and White-normalized `EngineEvaluation`.
- **`Sources/ChessTrainerCore/Openings/`**: `OpeningBook` prefix-indexed lookup over bundled Lichess ECO TSVs (`Sources/ChessTrainerCore/Resources/Openings/*.tsv`).
- **`Sources/ChessTrainerCore/Analysis/`**: `FeatureExtractor` & `PositionFeatures` extracting material balance, hanging pieces, pins, king safety, pawn structure, and tactical motifs.
- **`Sources/ChessTrainerCore/Hints/`**: `FoundationModelsHintService`, `HintPromptBuilder`, `EvaluateVariationTool` (`FoundationModels.Tool` backed by Stockfish), and `EvaluationConflictGuard`.
- **`Sources/ChessTrainerCore/Game/`**: `@MainActor @Observable GameController` managing game state, undo snapshots, opening updates, and cached graduated hints (Level 1 Area → Level 2 Idea → Level 3 Reveal).
- **`Sources/ChessTrainerApp/`**: SwiftUI views (`BoardView`, `HintPanelView`, `MoveHistoryView`, `SettingsView`, `ContentView`).

## Local Setup & Testing
1. Download Stockfish 17 NNUE network weights (gitignored in `Sources/ChessTrainerCore/Resources/NNUE/`):
   ```bash
   bash scripts/download_nnue.sh
   ```
2. Run the CLI test & Stockfish integration suite:
   ```bash
   swift run ChessTrainerTestsCLI
   ```
3. Open `Package.swift` in Xcode 26+ to build/run `ChessTrainerApp` on iOS 26+ or macOS 26+, or run `Tests/ChessTrainerCoreTests`.

## Agentic Workflows
- **Commit**: `.agents/skills/commit/SKILL.md` (Conventional Commits + pre-commit safety check)
- **Code Review**: `.agents/skills/code-review/SKILL.md` (3-subagent review using `.agents/templates/code_review.md`)
- **PR Publishing**: `.agents/skills/pr/SKILL.md` (`commit` → `code-review` → Blocker Gate → `gh pr` + `post_pr_review.sh`)
