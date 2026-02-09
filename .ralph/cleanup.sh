#!/bin/bash
# Clean up a Ralph teammate's worktree and merge its branch.
# Usage: bash .ralph/cleanup.sh <teammate-name> [--no-merge]
#
# Merges the teammate's branch into the current branch, then removes
# the worktree and deletes the branch.
#
# Use --no-merge to skip the merge (e.g., if you want to cherry-pick instead).
#
# Examples:
#   bash .ralph/cleanup.sh auth-fixer
#   bash .ralph/cleanup.sh auth-fixer --no-merge

set -euo pipefail

TEAMMATE=${1:?"Usage: cleanup.sh <teammate-name> [--no-merge]"}
NO_MERGE=${2:-""}

REPO_ROOT=$(git rev-parse --show-toplevel)
REPO_NAME=$(basename "$REPO_ROOT")
WORKTREE="${REPO_ROOT}/../${REPO_NAME}-wt-${TEAMMATE}"
BRANCH="fix/${TEAMMATE}"

# --- Check worktree exists ---

if ! git worktree list | grep -q "$WORKTREE"; then
  echo "WARNING: No worktree found at $WORKTREE"
  echo "Available worktrees:"
  git worktree list
  exit 1
fi

# --- Show final status ---

echo "=== Ralph teammate: $TEAMMATE ==="
if [ -f "$WORKTREE/PLAN.md" ]; then
  DONE=$(grep -c '^\- \[x\]' "$WORKTREE/PLAN.md" 2>/dev/null || echo 0)
  TODO=$(grep -c '^\- \[ \]' "$WORKTREE/PLAN.md" 2>/dev/null || echo 0)
  STUCK=$(grep -c 'STUCK' "$WORKTREE/PLAN.md" 2>/dev/null || echo 0)
  echo "Tasks: $DONE completed, $TODO remaining, $STUCK stuck"
fi

echo "Commits on $BRANCH:"
git log --oneline "$(git merge-base HEAD "$BRANCH")".."$BRANCH" 2>/dev/null || echo "(none)"

# --- Merge ---

if [ "$NO_MERGE" != "--no-merge" ]; then
  echo ""
  echo "Merging $BRANCH..."
  git merge "$BRANCH" --no-edit
fi

# --- Remove worktree ---

echo "Removing worktree at $WORKTREE..."
git worktree remove "$WORKTREE"

# --- Clean up branch ---

echo "Deleting branch $BRANCH..."
git branch -d "$BRANCH" 2>/dev/null || echo "Branch $BRANCH not fully merged, keeping it."

echo "Done."
