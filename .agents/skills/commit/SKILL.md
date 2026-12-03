---
name: commit
description: >-
  Stages and commits current working tree changes using Conventional Commits
  messaging and labeling (e.g., feat(), fix(), perf(), ci(), chore(),
  refactor(), test(), docs(), security()). Activate this skill whenever the user
  asks to commit work or automatically as Step 0 of the `pr` skill.
---

# Conventional Commit Skill (`commit`)

This skill inspects uncommitted working tree and staged changes, verifies no secrets or build/binary artifacts are included, determines the appropriate **Conventional Commits** type and scope, and creates a structured git commit.

---

## 1. Conventional Commit Types & Scopes

Always format the commit subject line as:

```text
<type>(<scope>): <concise imperative summary under 72 chars>
```

### Supported Commit Types (`<type>`)
| Type | When to Use | Example |
| :--- | :--- | :--- |
| `feat` | New feature, engine capability, hint prompt, or SwiftUI view | `feat(hints): add graduated 3-level Foundation Models hint panel` |
| `fix` | Bug fix in chess rules, Stockfish UCI parsing, feature extraction, or UI | `fix(engine): normalize UCI score sign for black to move` |
| `perf` | Optimization in board evaluation, opening lookup, or SwiftUI rendering | `perf(openings): index Lichess ECO lines by normalized SAN prefix` |
| `ci` | GitHub Actions workflows or build/test automation | `ci(workflows): add Swift package test workflow` |
| `chore` | Repo scaffolding, dependencies, `.gitignore`, scripts, or agent skills | `chore(agents): add commit, code-review, and pr skills` |
| `refactor` | Code restructuring without changing external behavior | `refactor(analysis): extract ray-scanning helper in FeatureExtractor` |
| `test` | Adding or updating unit/integration tests | `test(engine): verify Stockfish mate-in-1 and Elo limits` |
| `docs` | Documentation updates (`AGENTS.md`, `README.md`, `CLAUDE.md`) | `docs(agents): document NNUE download script and CLI test runner` |
| `security` | Input validation, prompt-injection hardening, or privacy safeguards | `security(hints): validate SAN candidate moves before UCI evaluation` |

### Common Scopes (`<scope>`)
- `engine` (`StockfishService`, `DifficultySettings`, `EngineAnalysis`)
- `openings` (`OpeningBook`, `Resources/Openings`)
- `analysis` (`FeatureExtractor`, `PositionFeatures`)
- `hints` (`FoundationModelsHintService`, `HintPromptBuilder`, `EvaluationConflictGuard`, `EvaluateVariationTool`)
- `game` (`GameController`)
- `ui` (`ChessTrainerApp`, `Views/`)
- `tests` (`ChessTrainerCoreTests`, `ChessTrainerTestsCLI`)
- `agents` (`.agents`, `.github`, `AGENTS.md`, `CLAUDE.md`)
- `repo` (broad multi-directory repository updates)

---

## 2. Step-by-Step Procedure

### Step 1: Inspect Working Tree Status & Diff
Run:
```bash
git status --short
git diff --stat
git diff --cached --stat
```
- If there are **no** tracked or untracked changes to commit (`git status --porcelain` is empty), report that the working tree is already clean and proceed (do not fail if called as a pre-step of `pr`).

### Step 2: Pre-Commit Safety Check
Verify that no prohibited files are staged:
- No `.build/`, `.swiftpm/`, `DerivedData/`, `.env`, or `*.nnue` network binaries.
- No hardcoded API keys, tokens, or credentials in the diff.

### Step 3: Stage & Commit with Conventional Message
1. Stage the relevant files (`git add -A` or scoped `git add <paths>`).
2. Choose the primary `<type>(<scope>): <description>` label that best represents the change (and include bullet points in the commit body when changes span multiple components).
3. Run `git commit`:
   ```bash
   git commit -m "<type>(<scope>): <imperative summary>" -m "- <detail 1>
   - <detail 2>"
   ```
4. Verify with `git log -1 --stat`.
