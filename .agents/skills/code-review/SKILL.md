---
name: code-review
description: >-
  Runs a 3-subagent Swift & Chess Trainer code review (Blockers & Issues,
  Performance & Swift Concurrency, and Security & Privacy) against the local main
  branch diff using .agents/templates/code_review.md and outputs the formatted
  review in chat. Invoked directly via /code-review or automatically by the pr skill.
---

# 3-Subagent Code Review Skill (`code-review`)

This skill syncs local `main`, computes the branch diff (`main...HEAD`), runs 3 parallel subagent reviews, renders the findings into `.agents/templates/code_review.md`, saves the output to `/tmp/pr_review_comment.md`, and prints the exact formatted review in chat.

---

## Step 1: Ensure Local `main` Is Up to Date & Generate the Diff

Run [prepare_diff.sh](./scripts/prepare_diff.sh) to sync `main` with `origin/main` and write the branch diff (`main...HEAD`) to `/tmp/pr_diff_against_main.patch`:

```bash
bash .agents/skills/code-review/scripts/prepare_diff.sh /tmp/pr_diff_against_main.patch
```

- Verify that `/tmp/pr_diff_against_main.patch` is non-empty.
- Do **not** review files that are unchanged relative to `main`.

---

## Step 2: Launch 3 Subagents in Parallel

Spawn **3 parallel subagents** (using `invoke_subagent` with `TypeName: "research"`). Pass each subagent `/tmp/pr_diff_against_main.patch` and [review-rubrics.md](./references/review-rubrics.md).

> **Review Scope & Strictness Rule (No Out-of-the-Blue Suggestions)**:
> - Evaluate **only** defects, risks, and material inefficiencies **directly introduced or modified by the diff against `main`**.
> - Do **not** invent stylistic nitpicks or theoretical micro-optimizations on small datasets.
> - If a category has no concrete, material issues in the diff, return `🟢 **None**`.

1. **Blockers & Issues Reviewer** (`Role: "PR Blockers and Issues Reviewer"`):
   - Evaluates Swift 6 compilation, ChessKit move/FEN/SAN correctness, Stockfish UCI handshake & score perspective, Foundation Models grounding & `EvaluationConflictGuard`, and SwiftUI state updates.
   - Outputs `### Blockers` (🔴 defects preventing publishing/merging) and `### Issues` (🟢/🟡/🔴 non-blocking findings).
2. **Performance & Concurrency Reviewer** (`Role: "Swift Performance and Concurrency Reviewer"`):
   - Evaluates actor isolation (`StockfishService`), `@MainActor` UI responsiveness, `FeatureExtractor` / `OpeningBook` algorithmic efficiency, and SwiftUI view re-renders.
   - Outputs `### Inefficiencies` (🟢/🟡/🔴).
3. **Security & Privacy Reviewer** (`Role: "Security and Privacy Reviewer"`):
   - Audits for exposed secrets/credentials, unsafe shell/process invocation, unvalidated UCI/SAN inputs, and on-device privacy guarantees.
   - Outputs `### Security` (🟢/🟡/🔴).

---

## Step 3: Consolidate Using `.agents/templates/code_review.md`

Read [.agents/templates/code_review.md](../../templates/code_review.md) and populate it with the 3 subagent responses into `/tmp/pr_review_comment.md` (keeping `<!-- agy-automated-pr-review -->` on line 1 and `Model Used for Review:` at the bottom, and stripping instructional HTML comments).

---

## Step 4: Output the Exact Review in Chat

Print the exact rendered review from `/tmp/pr_review_comment.md` directly in chat (minus the hidden HTML marker comment). When invoked via the `pr` skill, `/tmp/pr_review_comment.md` is also passed to `post_pr_review.sh` so the chat review and GitHub PR comment match 1:1.
