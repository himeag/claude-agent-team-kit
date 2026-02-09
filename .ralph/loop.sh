#!/bin/bash
# Ralph Wiggum loop — run from a worktree directory
# Usage: bash /path/to/project/.ralph/loop.sh [max_iterations]
#
# Each iteration: agent reads PLAN.md, implements next unchecked task,
# validates with build+test, marks [x] on success, commits, exits.
# Loop restarts with fresh context until all tasks are done.
#
# Key design decisions (from production experience):
# - --allowedTools is mandatory or agent pauses for permission
# - --max-turns 30 needed — full cycle needs 10-15 turns minimum
# - Agent rarely commits on its own — safety net auto-commits after each iteration
# - Fresh context per iteration is a feature, not a bug (state lives in PLAN.md + git)

set -euo pipefail

MAX_ITERATIONS=${1:-20}
ITERATION=0
BRANCH=$(git branch --show-current)
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
MAIN_REPO="$(cd "$SCRIPT_DIR/.." && pwd)"

echo "=== Ralph Wiggum Loop ==="
echo "Branch:         $BRANCH"
echo "Working dir:    $(pwd)"
echo "Main repo:      $MAIN_REPO"
echo "Max iterations: $MAX_ITERATIONS"
echo "========================="

# --- Pre-flight checks ---

# Ensure PLAN.md exists (the central state artifact)
if [ ! -f PLAN.md ]; then
  echo "ERROR: No PLAN.md found in $(pwd)"
  echo "Copy one from .ralph/plans/ first."
  exit 1
fi

# Ensure AGENTS.md exists (shared agent instructions)
if [ ! -f AGENTS.md ]; then
  echo "AGENTS.md not found, copying from main repo..."
  cp "$SCRIPT_DIR/AGENTS.md" ./AGENTS.md
fi

# --- Dependency installation ---
# Worktrees share git history but NOT installed dependencies.
# Customize this section for your package manager.

# Node.js projects: install via npm ci
# NOTE: Symlinks don't work with some bundlers (e.g., Turbopack rejects them).
# If you use a different package manager, replace this block.
if [ -f package.json ]; then
  if [ ! -d node_modules ] || [ -L node_modules ]; then
    if [ -L node_modules ]; then
      echo "Removing stale node_modules symlink..."
      rm node_modules
    fi
    if [ -f "$MAIN_REPO/package-lock.json" ]; then
      echo "Installing dependencies (npm ci)..."
      npm ci --silent
    elif [ -f "$MAIN_REPO/yarn.lock" ]; then
      echo "Installing dependencies (yarn install --frozen-lockfile)..."
      yarn install --frozen-lockfile --silent
    elif [ -f "$MAIN_REPO/pnpm-lock.yaml" ]; then
      echo "Installing dependencies (pnpm install --frozen-lockfile)..."
      pnpm install --frozen-lockfile --silent
    else
      echo "WARNING: No lockfile found. Running npm install..."
      npm install --silent
    fi
  fi
fi

# Python projects: uncomment and customize
# if [ -f requirements.txt ] && [ ! -d .venv ]; then
#   echo "Creating virtual environment and installing dependencies..."
#   python3 -m venv .venv
#   source .venv/bin/activate
#   pip install -r requirements.txt -q
# fi

# --- Environment files ---
# Gitignored files (secrets, env vars) don't exist in worktrees.
# Symlink them from the main repo.

if [ ! -f .env.local ] && [ -f "$MAIN_REPO/.env.local" ]; then
  echo "Symlinking .env.local from main repo..."
  ln -s "$MAIN_REPO/.env.local" ./.env.local
fi

# Add more env files as needed:
# [ ! -f .env ] && [ -f "$MAIN_REPO/.env" ] && ln -s "$MAIN_REPO/.env" ./.env

# --- Pre-flight build ---
# Verify the build works before starting iterations.
# Read the build command from AGENTS.md or use a default.

BUILD_CMD="npm run build"
if grep -q '^\- `.*`' AGENTS.md 2>/dev/null; then
  # Extract first backtick-wrapped command from the Validation section
  FIRST_CMD=$(grep -A5 '## Validation' AGENTS.md | grep -o '`[^`]*`' | head -1 | tr -d '`')
  if [ -n "$FIRST_CMD" ]; then
    BUILD_CMD="$FIRST_CMD"
  fi
fi

echo "Verifying build ($BUILD_CMD)..."
BUILD_OUTPUT=$(eval "$BUILD_CMD" 2>&1) || {
  echo "ERROR: Build failed before loop started."
  echo "$BUILD_OUTPUT" | tail -20
  exit 1
}
echo "Build OK. Starting loop."

# === Main Loop ===

while [ $ITERATION -lt $MAX_ITERATIONS ]; do
  ITERATION=$((ITERATION + 1))
  echo ""
  echo "--- Iteration $ITERATION / $MAX_ITERATIONS ---"
  echo "$(date '+%H:%M:%S') Starting..."

  # Run agent with scoped permissions and enough turns for a full cycle.
  # --allowedTools pre-approves specific tools so the agent runs unattended.
  # Customize the Bash(...) entries for your build/test commands.
  claude -p "Read PLAN.md and AGENTS.md.

CRITICAL RULES:
1. Find the first unchecked [ ] task in the Tasks section.
2. Implement ONLY that task — do not skip ahead or reorder.
3. Run the validation commands listed in AGENTS.md.
4. Do NOT mark [x] unless ALL validation commands pass.
5. If all pass: mark the task [x], move it to the Completed section, then git add and git commit.
6. If a task is marked HARD STOP: complete it, commit, then STOP — do not continue to the next task.
7. If validation fails 3 times on the same issue: add a STUCK note and move to the next task.
8. Stop when all tasks are checked or only STUCK tasks remain." \
    --model sonnet \
    --max-turns 30 \
    --allowedTools "Edit" "Write" "Read" "Glob" "Grep" \
      "Bash(npm run build)" "Bash(npm test)" \
      "Bash(git add *)" "Bash(git commit *)" "Bash(git diff *)" "Bash(git status)" "Bash(git log *)"
  # ^^^ CUSTOMIZE: Replace the Bash(...) entries with your build/test commands.
  # Examples:
  #   Python:  "Bash(pytest)" "Bash(mypy .)"
  #   Rust:    "Bash(cargo build)" "Bash(cargo test)"
  #   Go:      "Bash(go build ./...)" "Bash(go test ./...)"

  echo "$(date '+%H:%M:%S') Agent exited."

  # --- Safety net: auto-commit ---
  # The agent stages changes reliably but rarely commits on its own
  # (~1 in 9 opportunities across production runs). This catches the rest.
  if ! git diff --cached --quiet 2>/dev/null; then
    echo "Safety net: committing staged changes agent left uncommitted..."
    git add PLAN.md 2>/dev/null || true  # Ensure PLAN.md is always included
    git commit -m "ralph: auto-commit staged changes from iteration $ITERATION

Branch: $BRANCH
Plan: $(head -1 PLAN.md | sed 's/^# //')"
  fi

  # --- Check completion ---
  if ! grep -q '^\- \[ \]' PLAN.md 2>/dev/null; then
    echo ""
    echo "All tasks completed!"
    echo "Final git log:"
    git log --oneline -5
    break
  fi

  # Show remaining tasks
  echo "Remaining tasks:"
  grep '^\- \[ \]' PLAN.md || true
done

if [ $ITERATION -ge $MAX_ITERATIONS ]; then
  echo ""
  echo "WARNING: Hit max iterations ($MAX_ITERATIONS). Some tasks may be incomplete."
  echo "Remaining:"
  grep '^\- \[ \]' PLAN.md || echo "(none)"
fi
