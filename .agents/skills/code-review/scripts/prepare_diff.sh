#!/usr/bin/env bash
set -euo pipefail

# prepare_diff.sh
# Ensures the local 'main' branch is up to date with 'origin/main' (when a remote is configured)
# and outputs the diff between 'main' and the current HEAD (plus any staged/unstaged tracked changes).

OUTPUT_FILE="${1:-/tmp/pr_diff_against_main.patch}"

echo "==> Syncing local 'main' branch with origin/main..."
if git remote get-url origin >/dev/null 2>&1; then
  CURRENT_BRANCH="$(git rev-parse --abbrev-ref HEAD)"
  if [ "$CURRENT_BRANCH" = "main" ]; then
    git pull --ff-only origin main || git fetch origin main
  else
    git fetch origin main:main 2>/dev/null || git fetch origin main
  fi
else
  echo "No 'origin' remote reachable; using local 'main' branch reference."
fi

# Determine base ref (prefer local main, fall back to origin/main)
BASE_REF="main"
if ! git rev-parse --verify main >/dev/null 2>&1; then
  BASE_REF="origin/main"
fi

MERGE_BASE="$(git merge-base "$BASE_REF" HEAD)"
echo "==> Computing diff against $BASE_REF (merge-base: $MERGE_BASE)..."

{
  echo "# Diff against $BASE_REF (merge-base: $MERGE_BASE)"
  echo "# Generated at: $(date -u +"%Y-%m-%dT%H:%M:%SZ")"
  echo ""
  echo "## Changed Files Summary"
  git diff --stat "$MERGE_BASE"
  echo ""
  echo "## Unified Diff"
  git diff "$MERGE_BASE"
} > "$OUTPUT_FILE"

LINE_COUNT="$(wc -l < "$OUTPUT_FILE" | tr -d ' ')"
echo "==> Wrote $LINE_COUNT lines of diff to $OUTPUT_FILE"
