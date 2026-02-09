# Architecture: How the Pieces Fit Together

## Overview

This kit coordinates AI agent teams for feature development using two complementary execution patterns:

- **Agent Teams** — Parallel Claude instances with a shared task board, coordinated by a team lead
- **Ralph Wiggum Loops** — Autonomous iteration loops where an agent works in a git worktree until tests pass

The skill, agents, and scripts combine these into a single workflow.

## System Diagram

```
Feature Plan (your planned-*.md document)
    |
    v
/build-feature skill (SKILL.md)
    |
    v
team-planner agent ── reads codebase ──> Team Brief
    |                                    (teammates, contracts,
    |                                     file ownership, plans)
    v
Human Approval
    |
    v
+─────────────────────────────────────────────+
│ DOCS TRACK (single-shot, sequential)        │
│                                             │
│ flows-writer ─> test-writer                 │
│ (update docs)    (write E2E tests)          │
│                                             │
│ Requires plan approval before implementing  │
+─────────────────────────────────────────────+
    ||
    || runs in parallel
    ||
+─────────────────────────────────────────────+
│ CODE TRACK (ralph loops, parallel)          │
│                                             │
│ ┌──────────┐  ┌──────────┐  ┌──────────┐   │
│ │ worktree │  │ worktree │  │ worktree │   │
│ │ branch A │  │ branch B │  │ branch C │   │
│ │ PLAN.md  │  │ PLAN.md  │  │ PLAN.md  │   │
│ │ loop.sh  │  │ loop.sh  │  │ loop.sh  │   │
│ └──────────┘  └──────────┘  └──────────┘   │
│                                             │
│ Each iterates: implement → build → test     │
│ → mark done → commit → next task            │
+─────────────────────────────────────────────+
    |
    v (merge all branches)
    |
build-validator agent ── runs build + tests + contract checks
    |
    v
Integration Ralph Loop (if validation fails)
    |
    v
Human Review → Ship
```

## Components

### `/build-feature` Skill (`.claude/skills/build-feature/SKILL.md`)

The orchestration protocol. It defines the 6-step workflow:

1. Validate the plan file
2. Run team-planner to produce a brief
3. Present the plan for human approval
4. Create the agent team and spawn teammates
5. Integration and validation
6. Report results

The skill doesn't write code — it coordinates. It's essentially a runbook for an AI team lead.

### team-planner Agent (`.claude/agents/team-planner.md`)

A read-only agent that converts a feature plan into a structured team brief. It:
- Reads the feature plan and explores the codebase
- Decomposes work into parallel workstreams
- Maps file ownership (no file in two workstreams)
- Defines shared contracts (test IDs, interfaces)
- Generates spawn prompts for each teammate
- Chooses execution modes (single-shot vs ralph)

### build-validator Agent (`.claude/agents/build-validator.md`)

A diagnostic agent that validates the integrated result. It:
- Runs build, unit tests, and E2E tests
- Detects skipped tests (treats them as failures)
- Verifies shared contracts across components, constants, and test files
- Produces a structured pass/fail report

### Ralph Loop Scripts (`.ralph/`)

Bash infrastructure for autonomous agent iteration:

- **`loop.sh`** — The core loop. Each iteration: agent reads PLAN.md, implements one task, validates, marks done, commits. Safety net auto-commits if agent forgets.
- **`launch.sh`** — Creates a git worktree and starts loop.sh in a tmux window.
- **`cleanup.sh`** — Merges the worktree branch and removes the worktree.
- **`AGENTS.md`** — Shared agent instructions (validation commands, code guidelines).

## Execution Modes

| Mode | Used For | How It Works | Review |
|------|----------|--------------|--------|
| **Single-shot** | Creative/subjective work | Spawn once, plan approval, implement | Human reviews plan and output |
| **Ralph loop** | Mechanical/verifiable work | Iterate in worktree until tests pass | Machine validates via build+test |

**Decision criteria for Ralph:**
1. Output is machine-verifiable (tests pass, build succeeds)
2. Scope is tightly bounded (specific files)
3. Does NOT require judgment (no UX, no API design)
4. Could take multiple attempts

When in doubt, default to single-shot.

## Shared Contracts

The most important coordination mechanism. When two agents share a boundary (one creates a component, another tests it), they need to agree on identifiers. Without contracts, they independently invent different values and nothing works at integration time.

Contracts are defined by the team-planner and embedded in both agents' spawn prompts. See [docs/shared-contracts-guide.md](shared-contracts-guide.md) for details.

## Git Worktree Isolation

Ralph loops use git worktrees for isolation:

```
your-project/              (main repo, team lead works here)
your-project-wt-teammate-a/ (worktree, branch fix/teammate-a)
your-project-wt-teammate-b/ (worktree, branch fix/teammate-b)
```

Each worktree has its own working directory and branch but shares git history. Agents can't interfere with each other's uncommitted changes.

**Worktree gotchas** (handled by `loop.sh`):
- `node_modules` doesn't exist — `loop.sh` runs `npm ci`
- `.env.local` doesn't exist — `loop.sh` symlinks from main repo
- Need `-b` flag to create new branches with worktrees

## Cost Model

Real numbers from production runs (Claude Sonnet):

| Component | Cost | Notes |
|-----------|------|-------|
| Ralph iteration | ~$1-2 | One task: read → implement → build → test → commit |
| Single-shot teammate | ~$3-8 | Depends on complexity |
| team-planner | ~$2-4 | Reads plan + explores codebase |
| build-validator | ~$1-3 | Runs commands + greps for contracts |
| **Typical feature** | **$15-30** | 3-4 Ralph teammates + 2 single-shot docs track |

Set `max_iterations` on Ralph teammates to cap cost. If a teammate can't fix it in N iterations, escalate to a human.
