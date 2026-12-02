# Chess Trainer Code Review Rubrics

Evaluate **only** lines added or modified in `/tmp/pr_diff_against_main.patch`.

## 1. Blockers & Issues
- **Blocker (🔴)**:
  - Broken Swift 6 compilation, missing `@available(iOS 26.0, macOS 26.0, *)` guards, or data races (`Sendable` violations).
  - Wrong Stockfish UCI score sign (Stockfish reports side-to-move centipawns/mate; must normalize consistently).
  - Illegal move or invalid SAN/FEN handling that can crash or desynchronize `GameController` and `Board`.
  - Foundation Models hint system leaking `bestMoveSAN` on Level 1/2 or contradicting negative engine evaluations without `EvaluationConflictGuard`.
  - Missing `SystemLanguageModel.default.availability` check or showing hint UI when unavailable.
- **Issue (🟡 / 🟢)**:
  - Edge-case bugs in `FeatureExtractor` (pins, hanging pieces, castling, en passant, promotion).
  - Missing unit/integration test coverage for newly added core logic.

## 2. Performance & Swift Concurrency
- **Inefficiency (🔴 / 🟡 / 🟢)**:
  - Blocking `@MainActor` with synchronous Stockfish search or heavy file parsing.
  - Interleaving UCI commands concurrently instead of serializing through `StockfishService` actor.
  - Re-running Stockfish analysis when escalating graduated hints (Level 1 → 2 → 3) on the same FEN.
  - Unbounded memory growth in snapshots or SwiftUI view bodies doing O(N²) work on every render.

## 3. Security & Privacy
- **Security (🔴 / 🟡 / 🟢)**:
  - Hardcoded secrets, tokens, or `.env` / `.nnue` binaries committed to git.
  - Unvalidated LLM tool arguments passed to Stockfish without legal-move verification (`Move(san:position:)`).
  - Unexpected network calls for user positions or off-device model exfiltration.
