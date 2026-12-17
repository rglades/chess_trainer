<div align="center">

# Chess Trainer

### *Stockfish calculates the truth. Classical chess masters & on-device AI teach you how to see it.*

[![Platforms](https://img.shields.io/badge/Platforms-iOS%2026%2B%20%7C%20macOS%2026%2B-0A84FF?style=for-the-badge&logo=apple&logoColor=white)](#quick-start)
[![Swift](https://img.shields.io/badge/Swift-6.0-F05138?style=for-the-badge&logo=swift&logoColor=white)](#architecture)
[![Engine](https://img.shields.io/badge/Engine-Stockfish%2017%20NNUE-2EA44F?style=for-the-badge)](#architecture)
[![AI](https://img.shields.io/badge/Coaching-Apple%20Foundation%20Models-8E44AD?style=for-the-badge&logo=apple&logoColor=white)](#how-the-ai-coach-works)
[![Privacy](https://img.shields.io/badge/100%25%20Local-Offline%20%26%20Private-111827?style=for-the-badge)](#local-first-privacy)

<br/>

**A cross-platform SwiftUI chess training app where Stockfish 17 evaluates positions and Apple's on-device Foundation Models (or your own local Ollama / LM Studio server) coaches you with grounded 2D board facts, classical chess theory, and graduated hints—zero cloud API keys required.**

</div>

---

## What Makes Chess Trainer Different

Most chess apps either throw a bare `+1.42` eval number at you or lock AI explanations behind a cloud subscription. **Chess Trainer** runs **100% locally on your iPhone or Mac** and pairs Stockfish's precision with a deterministic 2D verification layer so the on-device AI teaches real chess without hallucinating impossible moves.

<table>
<tr>
<td width="50%" valign="top">

### 2-Level Graduated Coaching
- **Level 1 — Positional**: Gives a verified 1-sentence board diagnosis, a concise classical strategic principle, and a Socratic candidate-move question—*without* leaking the move or destination square.
- **Level 2 — Reveal**: Draws the best move arrow on the board and explains **why** it works (threats resolved, targets attacked, friendly pieces defended, and why a tempting alternative falls short).

</td>
<td width="50%" valign="top">

### Visual Board Overlays
- **Focus Piece Highlight (Cyan)**: Points your eye to the key piece without spoiling its destination.
- **Threat Highlight (Red)**: Flags pieces under direct attack.
- **Imbalance Targets (Orange)**: Highlights key enemy targets and central squares.
- **Best Move Arrow (Green)**: Appears on Level 2 Reveal alongside the explanation.

</td>
</tr>
<tr>
<td width="50%" valign="top">

### Grounded in Classical Chess Theory
Every positional hint draws exclusively from five timeless public-domain chess classics:
- **José Raúl Capablanca** — *Chess Fundamentals*
- **Aron Nimzowitsch** — *My System*
- **Emanuel Lasker** — *Lasker's Manual of Chess*
- **Edward Lasker** — *Chess Strategy*
- **Wilhelm Steinitz** — *Positional Principles*

</td>
<td width="50%" valign="top">

### Built for Focused Practice
- **Full-Width Edge-to-Edge Board**: Maximized portrait chessboard on iPhone with customizable board themes & piece styles.
- **8 Elo Presets + Custom UCI**: From beginner (`~800 Elo`) up to master (`~3000 Elo`), plus custom `UCI_Elo` (1320–3190) and `Skill Level` (0–20).
- **Interactive Move History Review**: Tap any earlier move to inspect the board and replay the exact hints you requested on that turn.
- **Zen Mode**: One tap hides all hints, eval bars, and overlays for pure distraction-free play.

</td>
</tr>
</table>

---

## App Preview

### Graduated 2-Level Coaching (Same Position)

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/level1-positional.jpg" width="320" alt="Level 1 Positional Hint with Focus Highlight" /><br/>
      <sub><b>Level 1: Positional</b> — Board diagnosis, focus square highlight, and guiding question</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/level2-reveal-re1.jpg" width="320" alt="Level 2 Reveal with Move Arrow" /><br/>
      <sub><b>Level 2: Reveal</b> — Best move arrow (Re1) and grounded explanation</sub>
    </td>
  </tr>
</table>

### Practice, Strength & Local AI Controls

<table>
  <tr>
    <td align="center" width="33%">
      <img src="docs/screenshots/move-history-eval.jpg" alt="Full-Width Board, Eval Bar, and Move History" /><br/>
      <sub><b>Eval Bar &amp; Saved Hint History</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/new-game-elo.jpg" alt="8-Level Stockfish Elo Selector" /><br/>
      <sub><b>8 Stockfish Strength Presets</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/settings-coaching-ai.jpg" alt="Coaching, Zen Mode, and Local AI Settings" /><br/>
      <sub><b>Zen Mode &amp; 100% Local AI</b></sub>
    </td>
  </tr>
</table>

---

## How the AI Coach Works

Small on-device models (~3B parameters) are great at natural language, but struggle with raw 2D chess geometry. Chess Trainer solves this with a **True Hybrid Grounding Pipeline**:

```mermaid
flowchart LR
    A["Board Position (FEN)"] --> B["Stockfish 17 MultiPV<br/>(Top 3 Lines + Threat Probe)"]
    B --> C["ChessKit FeatureExtractor<br/>(2D Move Diff, Pins, Pawn Breaks,<br/>Active Squares, Classical Playbook)"]
    C --> D["HintPromptBuilder<br/>(Verified Lead + Active-Square Brief)"]
    D --> E["On-Device AI<br/>(Apple Foundation Models<br/>or Ollama / LM Studio)"]
    E --> F["EvaluationConflictGuard<br/>(Active-Square Allowlist, Geometry,<br/>Polarity & Move-Leak Audit)"]
    F --> G["SwiftUI Board Overlays<br/>& Graduated Hint Card"]
```

### Why Hints Stay Truthful
1. **Verified Sentence 1 (Deterministic Swift)**: The board diagnosis (Level 1) or move reveal (Level 2) is constructed directly from ChessKit's real attack maps and Stockfish's best move.
2. **Active-Square Allowlist**: The LLM is strictly restricted to the **2–6 active squares** relevant to the current position—preventing off-board hallucinations like *"knight controls a1"*.
3. **Geometry & Polarity Guard**: `EvaluationConflictGuard` verifies piece ownership, real piece attack maps, friendly-vs-enemy verb polarity (rejecting *"attacks your own pawn"* or *"defends the enemy piece"*), evaluation alignment, and zero pre-reveal move leaks.
4. **One-Tap External AI Export**: Want a deep dive with a frontier model? Tap **Copy AI Coaching Prompt** in the `•••` menu to copy a complete, Stockfish-grounded position brief straight to your clipboard.

---

## Local-First Privacy

| Mode | How It Runs | Internet Required? |
| :--- | :--- | :---: |
| **Apple Foundation Models** *(Default)* | On-device via Apple Intelligence (`SystemLanguageModel`) | No (Offline) |
| **Local OpenAI-Compatible** *(Optional)* | Connect over Wi-Fi/localhost to **Ollama** (`:11434/v1`) or **LM Studio** (`:1234/v1`) | No (Local Network Only) |
| **Copy AI Coaching Prompt** *(Optional)* | Copies a grounded coaching prompt to your clipboard for any chatbot you choose | User-Initiated |

No analytics, no accounts, no cloud API keys stored in the app.

---

## Architecture

```text
Sources/
├── ChessTrainerCore/
│   ├── Engine/       # StockfishService actor, MultiPV analysis, DifficultySettings (Elo / Skill Level)
│   ├── Openings/     # Prefix-indexed ECO OpeningBook over bundled TSV datasets
│   ├── Analysis/     # FeatureExtractor & PositionFeatures (2D diffs, pins, hanging pieces, pawn breaks, plans)
│   ├── Hints/        # FoundationModelsHintService, HintPromptBuilder, EvaluationConflictGuard, StrategicPlaybook
│   └── Game/         # @MainActor @Observable GameController, CoachingPreferences, AppearanceSettings
├── ChessTrainerApp/  # SwiftUI views: BoardView, ContentView, HintPanelView, MoveHistoryView, SettingsView
└── ChessTrainerTestsCLI/
                      # CLI integration runner + 25-position live HintBenchmark suite
```

---

## Quick Start

### Prerequisites
- **Xcode 26+** on macOS (for iOS 26+ / macOS 26+ builds and Apple Foundation Models)
- **Swift 6** toolchain

### 1. Download Stockfish 17 NNUE Weights
The NNUE neural network weights are gitignored to keep the repository lightweight:
```bash
bash scripts/download_nnue.sh
```

### 2. Run Unit Tests & Live Stockfish/AI Verification
```bash
# Run SwiftPM unit tests (47 tests covering engine, openings, features, guard, preferences)
swift test

# Run the CLI integration suite (Stockfish + live Apple Foundation Models)
swift run ChessTrainerTestsCLI

# Run the live on-device coaching benchmark (10-position quick or 25-position full)
swift run ChessTrainerTestsCLI --benchmark-quick
swift run ChessTrainerTestsCLI --benchmark
```

### 3. Build & Run on iPhone or Mac
Open `ChessTrainer.xcodeproj` (or `Package.swift`) in **Xcode 26+**, select your iPhone or Mac target, and press **⌘R**.

---

## Customization

- **Board Themes**: Classic Green, Warm Wood, Ocean Teal, Slate Blue, Obsidian, and more.
- **Piece Styles**: Classic, Outlined, Modern Badge, Minimalist, Ivory & Ebony, Royal Gold, Neon Glow, Wooden Tokens, Bold High-Contrast.
- **Coaching Controls**: Toggle hints on/off globally, enable/disable Level 1 or Level 2 individually, toggle board arrows/highlights, or switch on **Zen Mode** from the `•••` menu.
