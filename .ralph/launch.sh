#!/bin/bash
# Launch a Ralph loop for a teammate in a new tmux window.
# Usage: bash .ralph/launch.sh <teammate-name> <plan-file> [max_iterations]
#
# Creates a git worktree on a new branch, copies the plan in, and starts
# loop.sh in a new tmux window. The window stays open after completion
# so you can inspect results.
#
# Prerequisites:
#   - Must be run from the repo root
#   - Must be inside a tmux session (start one with: tmux new -s ralph)
#
# Example:
#   bash .ralph/launch.sh auth-fixer .ralph/plans/auth-fix.md 15

set -euo pipefail

TEAMMATE=${1:?"Usage: launch.sh <teammate-name> <plan-file> [max_iterations]"}
PLAN_FILE=${2:?"Usage: launch.sh <teammate-name> <plan-file> [max_iterations]"}
MAX_ITERATIONS=${3:-20}

REPO_ROOT=$(git rev-parse --show-toplevel)
REPO_NAME=$(basename "$REPO_ROOT")
WORKTREE="${REPO_ROOT}/../${REPO_NAME}-wt-${TEAMMATE}"
BRANCH="fix/${TEAMMATE}"

# --- Preflight checks ---

if [ -z "${TMUX:-}" ]; then
  echo "ERROR: Not in a tmux session."
  echo "Start one with: tmux new -s ralph"
  exit 1
fi

if [ ! -f "$PLAN_FILE" ]; then
  echo "ERROR: Plan file not found: $PLAN_FILE"
  exit 1
fi

if git worktree list | grep -q "$WORKTREE"; then
  echo "ERROR: Worktree already exists at $WORKTREE"
  echo "Remove it first: git worktree remove $WORKTREE"
  exit 1
fi

# --- Create worktree ---

echo "Creating worktree at $WORKTREE on branch $BRANCH..."
git worktree add -b "$BRANCH" "$WORKTREE"

# --- Copy plan into worktree ---

cp "$PLAN_FILE" "$WORKTREE/PLAN.md"
echo "Copied $PLAN_FILE -> $WORKTREE/PLAN.md"

# --- Launch in tmux window ---
# loop.sh handles the rest: env file symlinks, dependency install,
# AGENTS.md copy, and pre-flight build verification.
# Window stays open after loop finishes so you can read the output.

tmux new-window -n "ralph-${TEAMMATE}" -c "$WORKTREE" \
  "bash ${REPO_ROOT}/.ralph/loop.sh ${MAX_ITERATIONS} 2>&1; echo ''; echo '=== Ralph loop finished. Press Enter to close. ==='; read"

echo "Launched ralph-${TEAMMATE} in tmux window."
echo "Switch to it: tmux select-window -t ralph-${TEAMMATE}"
