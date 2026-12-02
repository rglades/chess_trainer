#!/usr/bin/env bash
set -euo pipefail

# post_pr_review.sh
# Posts the 4-subagent PR review markdown file as a comment on the current branch's GitHub PR.
# If an older automated review comment exists (identified by <!-- agy-automated-pr-review -->
# or "Model Used for Review:"), it hides (minimizes) the old comment before posting the new one.

REVIEW_FILE="${1:-/tmp/pr_review_comment.md}"
PR_NUMBER="${2:-}"

if [ ! -f "$REVIEW_FILE" ]; then
  echo "Error: Review comment file not found at $REVIEW_FILE" >&2
  exit 1
fi

# Ensure marker is present so future runs can identify and hide this comment
if ! grep -q "<!-- agy-automated-pr-review -->" "$REVIEW_FILE"; then
  TMP_FILE="$(mktemp)"
  {
    echo "<!-- agy-automated-pr-review -->"
    cat "$REVIEW_FILE"
  } > "$TMP_FILE"
  mv "$TMP_FILE" "$REVIEW_FILE"
fi

# Resolve PR number if not explicitly passed
if [ -z "$PR_NUMBER" ]; then
  PR_NUMBER="$(gh pr view --json number -q '.number' 2>/dev/null || true)"
fi

if [ -z "$PR_NUMBER" ]; then
  echo "Error: Could not find an open PR for the current branch. Create the PR first with 'gh pr create'." >&2
  exit 1
fi

REPO_OWNER="$(gh repo view --json owner -q '.owner.login')"
REPO_NAME="$(gh repo view --json name -q '.name')"

echo "==> Checking PR #$PR_NUMBER in $REPO_OWNER/$REPO_NAME for previous automated review comments..."

# Query comments on the PR via GraphQL to get node IDs, bodies, and minimization status
OLD_COMMENT_IDS="$(gh api graphql -f query='
  query($owner: String!, $name: String!, $number: Int!) {
    repository(owner: $owner, name: $name) {
      pullRequest(number: $number) {
        comments(first: 100) {
          nodes {
            id
            isMinimized
            body
          }
        }
      }
    }
  }
' -f owner="$REPO_OWNER" -f name="$REPO_NAME" -F number="$PR_NUMBER" \
  --jq '.data.repository.pullRequest.comments.nodes[] | select(.isMinimized == false and ((.body | contains("<!-- agy-automated-pr-review -->")) or (.body | contains("Model Used for Review:")))) | .id' || true)"

if [ -n "$OLD_COMMENT_IDS" ]; then
  while IFS= read -r COMMENT_NODE_ID; do
    [ -z "$COMMENT_NODE_ID" ] && continue
    echo "==> Hiding outdated review comment ($COMMENT_NODE_ID)..."
    gh api graphql -f query='
      mutation($id: ID!) {
        minimizeComment(input: {subjectId: $id, classifier: OUTDATED}) {
          minimizedComment {
            isMinimized
          }
        }
      }
    ' -f id="$COMMENT_NODE_ID" >/dev/null
  done <<< "$OLD_COMMENT_IDS"
else
  echo "==> No previous unminimized review comments found."
fi

echo "==> Uploading new PR review comment to PR #$PR_NUMBER..."
gh pr comment "$PR_NUMBER" --body-file "$REVIEW_FILE"
echo "==> Successfully posted PR review comment on PR #$PR_NUMBER."
