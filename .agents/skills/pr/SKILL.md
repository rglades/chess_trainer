---
name: pr
description: >-
  First invokes the `commit` skill to commit any pending changes using Conventional
  Commits, then invokes the `code-review` skill to run the 3-subagent review against
  local main, enforces the Blocker Gate, pushes and creates/updates the GitHub PR
  (hiding older review comments), and verifies PR CI checks. Activate every time the
  user invokes /pr or asks to push, create, or update a PR.
---

# Commit + PR Publishing Skill (`pr`)

This skill orchestrates the full PR lifecycle by composing **`commit`** and **`code-review`**, enforcing the Blocker Gate, publishing the PR and review comment via `gh` CLI, and verifying any GitHub Actions CI checks.

---

## When to Run This Skill

1. **Direct invocation**: Whenever the user invokes `/pr` or asks to create/update a PR.
2. **Push-to-PR trigger**: Whenever the user asks to push to a PR or update a PR branch.
3. **Post-review fix trigger**: Whenever the user asks to fix issues/inefficiencies from a PR review and push those fixes back up to an open PR — **always** refresh the PR code review comment after pushing so addressed findings are removed and outdated review comments are hidden.

---

## Step-by-Step Procedure

### Step 0: Invoke `commit` Skill (`../commit/SKILL.md`)

Read and execute [.agents/skills/commit/SKILL.md](../commit/SKILL.md):
1. Commit any uncommitted changes using Conventional Commits (`feat()`, `fix()`, `perf()`, `ci()`, `chore()`, etc.).
2. If currently on `main`, switch to a descriptive feature branch (`git checkout -b <type>/<short-name>`) so `main` stays clean.

---

### Step 1: Invoke `code-review` Skill (`../code-review/SKILL.md`)

Read and execute [.agents/skills/code-review/SKILL.md](../code-review/SKILL.md) to:
1. Sync local `main` with `origin/main` and compute `main...HEAD` (`/tmp/pr_diff_against_main.patch`).
2. Run the 3 parallel review subagents (`Blockers & Issues`, `Performance & Concurrency`, `Security & Privacy`).
3. Render `/tmp/pr_review_comment.md` using [.agents/templates/code_review.md](../../templates/code_review.md).

---

### Step 2: Blocker Gate

> **CRITICAL BLOCKER GATE**:
> - **If `/tmp/pr_review_comment.md` contains ANY 🔴 Blockers**: **STOP immediately.** Do **NOT** run `git push`, do **NOT** create or update the PR on GitHub, and do **NOT** post a PR comment. Print the full rendered review from `/tmp/pr_review_comment.md` directly in chat, highlight the 🔴 Blockers, and ask the user whether to fix them before re-running `/pr`.
> - **Only when ZERO 🔴 Blockers are found (`🟢 None`)**, proceed to Step 3.

---

### Step 3: Push Branch, Create/Update PR, Post Comment, & Print Review in Chat

1. Push the committed branch to `origin` (`git push -u origin HEAD`).
2. Format the PR body using [.agents/templates/pr_description.md](../../templates/pr_description.md) (`Problem`, `Changes`, `Explanation`, `Validation` table) and derive a Conventional Commits PR title summarizing the full `main..HEAD` scope. Update **both** `--title` and `--body-file` when creating a new PR (`gh pr create`) or updating an existing PR (`gh pr edit`).
3. Run [post_pr_review.sh](./scripts/post_pr_review.sh) to automatically hide any previous `<!-- agy-automated-pr-review -->` comment on the PR and post `/tmp/pr_review_comment.md` as the authenticated GitHub user:

```bash
bash .agents/skills/pr/scripts/post_pr_review.sh /tmp/pr_review_comment.md
```

4. **Print the exact same rendered code review from `/tmp/pr_review_comment.md` directly in chat** so the chat output and GitHub PR comment match 1:1.

### Step 3b: Refreshing the PR Review Comment After Fixing Reported Issues

Whenever you fix issues, inefficiencies, or blockers raised in an earlier review and push those fixes to an open PR:
1. Remove every addressed finding from `/tmp/pr_review_comment.md` (either by re-running the `code-review` skill against `main...HEAD` for substantial changes, or by updating `/tmp/pr_review_comment.md` to drop the resolved items and mark cleared sections `🟢 **None**` with the fix commit SHA).
2. Re-run `bash .agents/skills/pr/scripts/post_pr_review.sh /tmp/pr_review_comment.md` so the outdated review comment is hidden and the PR displays only unresolved findings (or an all-`🟢 None` review).
3. Update the PR description (`gh pr edit --body-file ...`) if the fixes changed behavior, validation counts, or architecture.

---

### Step 4: Check PR CI Status (If Configured)

After pushing the branch and posting the review comment:
1. Check GitHub Actions / CI status checks on the PR if any workflows exist:
   ```bash
   gh pr checks --watch || gh pr checks || true
   ```
2. If any check fails, fetch the failed job logs (`gh run view <run_id> --log-failed`) and summarize the root cause.
