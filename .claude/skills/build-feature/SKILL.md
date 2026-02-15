---
name: build-feature
description: Build a planned feature using an agent team — plans the work, gets approval, then spawns teammates to execute in parallel
disable-model-invocation: true
argument-hint: "[path to feature plan document]"
---

# Build Feature

Take a planned feature document and build it using a coordinated agent team. The team always includes a docs track (user-flows + tests) running alongside code implementation teammates.

## Step 1: Validate the Plan File

If `$ARGUMENTS` is provided, use it as the plan file path. Otherwise, ask the user which plan to implement using AskUserQuestion.

To find available plans, search the project for feature plan documents. By convention these are markdown files with names like `planned-*.md`, but your project may use a different pattern.

Verify the file exists. Read it briefly to confirm it's a feature plan (has sections like "Problem Statement", "Recommended Approach", "Implementation Phases"). If it doesn't look like a plan, tell the user and stop.

## Step 2: Run team-planner to Produce the Brief

Launch the `team-planner` agent with this prompt:

> Read the feature plan at `[plan file path]` and produce a team brief for implementing it.

The agent will return a structured brief with:
- Feature overview
- Teammate list with dependencies
- Spawn prompts for each teammate (include shared contracts + scope guard)
- File ownership map
- Task list
- Quality gates

**Important**: The team-planner should generate spawn prompts that include:
1. **Shared Contracts Checklist** — test IDs, component APIs, file ownership boundaries
2. **Scope Guard** — explicit list of IN-SCOPE and OUT-OF-SCOPE changes
3. **Self-Validation Steps** — checklist teammate should complete before reporting done

## Step 3: Present the Plan for Approval

Show the user a concise summary of what the team will do:

1. **Feature overview** (from the brief)
2. **Team structure** — how many teammates, their names, roles, and execution modes
3. **Execution modes** — which teammates run as single-shot vs Ralph loops, with exit conditions and iteration caps for Ralph teammates
4. **Shared contracts** — test IDs and interfaces that multiple teammates must agree on
5. **Docs track** — which docs get updated, which test files get created, which views/contexts have E2E coverage
6. **Code track** — what code teammates will build, in what order
7. **File ownership** — the full map so the user can spot conflicts
8. **Estimated teammates** — total count (docs track + code teammates)

Then ask the user using AskUserQuestion:

- **Approve** — proceed with creating the agent team
- **Adjust** — user provides feedback, re-run team-planner with adjustments
- **Cancel** — stop without creating a team

If the user chooses "Adjust", incorporate their feedback and re-run the team-planner agent (or modify the brief yourself if the change is minor). Then present again.

## Step 4: Create the Agent Team

Once approved, create the agent team using the brief. Follow this sequence:

### 4a. Set up the team

Create an agent team to implement the feature based on the plan.

### 4b. Spawn docs track teammates (always first)

Spawn `flows-writer` using the spawn prompt from the team-planner brief. This teammate:
- Updates the relevant user-flow or feature documentation with new scenarios
- Must complete BEFORE `test-writer` starts
- Runs independently from code teammates

After `flows-writer` completes and you approve their plan, spawn `test-writer` using its spawn prompt. This teammate:
- Writes E2E tests mapping 1:1 to the new user-flow scenarios
- References the scenarios flows-writer just added
- Uses the exact test ID values from the brief's Shared Contracts section
- Must cover ALL views/contexts listed in the brief — verify the spawn prompt enumerates every one
- Runs independently from code teammates

**Component-Test ID Patterns**

Test IDs must follow this pattern to avoid build failures:

✅ **Components**: Hardcoded strings in JSX
```tsx
<div data-testid="feature-panel">
```

✅ **Tests**: Import constants from fixtures
```typescript
import { TEST_IDS } from '@/tests/fixtures/test-ids';
await page.getByTestId(TEST_IDS.FEATURE_PANEL).click();
```

❌ **NEVER**: Components importing from tests/
```tsx
// FAIL - @/ only maps to src/, tests/ is outside
import { TEST_IDS } from '@/tests/fixtures/test-ids';
```

**Why**: The `@/` alias typically only maps to `src/`, and `tests/` is outside the src directory. Components cannot import from tests/.

Include this pattern in all spawn prompts that mention test IDs. The team-planner brief's Shared Contracts section should list exact testid strings (not import paths).

### 4c. Spawn code teammates (parallel with docs track)

Spawn code teammates from the brief in dependency order:
- Teammates with no dependencies can be spawned immediately (parallel with docs track)
- Teammates with dependencies wait for their dependencies to complete

**React Implementation Checklist (for frontend teammates)**

Frontend teammates working with React must follow these patterns to avoid common bugs:

1. **List keys must use stable IDs**, not array indices
   ```tsx
   // ✅ CORRECT
   {items.map(item => <Card key={item.id} {...item} />)}

   // ❌ WRONG - breaks on reorder/filter/streaming updates
   {items.map((item, idx) => <Card key={idx} {...item} />)}
   ```

2. **SSE/streaming requires stable keys** — partial updates rely on React reconciling by ID
3. **Optimistic updates** should update local state immediately (don't wait for full page refresh)
4. **Reference existing patterns** before implementing new ones — check similar components in the codebase

Include this checklist in all frontend code teammate spawn prompts.

**For `single-shot` teammates** (default):
1. Spawn with their prompt from the brief (includes scope guard + shared contracts checklist)
2. Review and approve their plan before they implement
3. After completion, verify shared contracts checklist is complete (see Step 4d-1 below)
4. Run intermediate quality gate check (see Step 4d-2 below)
5. If quality gates fail, send them feedback to fix issues

**For `ralph` teammates:**

Ralph teammates run in git worktrees via the Ralph loop. The `.ralph/` scripts handle everything — worktree creation, dependency install, tmux window, and the iteration loop.

1. **Write the PLAN.md** from the team-planner brief's `plan:[teammate-name]` block to `.ralph/plans/[teammate-name].md`.

2. **Launch** — one command per teammate, creates worktree + tmux window:
   ```bash
   bash .ralph/launch.sh [teammate-name] .ralph/plans/[teammate-name].md [max_iterations]
   ```
   This automatically: creates a worktree on `fix/[teammate-name]`, copies the plan, opens a tmux window named `ralph-[teammate-name]`, and starts `loop.sh` (which handles dependency installation, env files, and pre-flight build).

3. **Monitor progress** — check remaining tasks from the main window:
   ```bash
   grep '^\- \[ \]' ../$(basename $(pwd))-wt-[teammate-name]/PLAN.md
   ```
   Or switch to the tmux window: `tmux select-window -t ralph-[teammate-name]`

4. **When complete**, merge and clean up — one command:
   ```bash
   bash .ralph/cleanup.sh [teammate-name]
   ```
   This merges the branch, removes the worktree, and deletes the branch. Use `--no-merge` to skip the merge if you want to cherry-pick instead.

Ralph teammates do NOT need plan approval — the PLAN.md from the team-planner IS their plan. They iterate autonomously until their exit condition is met.

**Ralph Loop: Continuous Execution**

When spawning Ralph teammates, it's critical they understand they run continuously without interruption:

- **The spawn prompt IS the complete specification** — no planning phase between turns
- **Execute all turns continuously** — Turn 1 → 2 → 3 → done
- **No plan approvals** between iterations — the PLAN.MD contains the full plan upfront
- **Only pause** if truly blocked (missing files, API errors, scope ambiguity) or scope changes
- **Never ask** "should I proceed?" or "is my plan ready?" — execute immediately

Add this to all Ralph spawn prompts:

> **CRITICAL: Continuous Execution Mode**
>
> You are running in a Ralph loop. Your PLAN.md is the complete specification. Execute all tasks continuously across multiple turns without pausing for approvals. Only stop if blocked by errors or missing information. Do NOT enter plan mode between turns.

**Tmux requirement:** Ralph teammates need a tmux session. If not in tmux, `launch.sh` will error with instructions. Start one with `tmux new -s ralph`.

### 4d. Coordinate dependencies and validate

As teammates complete:

**4d-1. Verify Shared Contracts**

Before approving a teammate's completion, ask them:
- "Did you verify all shared contracts (test IDs, component APIs, patterns)?"
- Check against the brief's Shared Contracts section
- **For test-related work**: Explicitly confirm they checked:
  - All test IDs follow the agreed pattern
  - No new test IDs created outside shared contracts
  - CSS selectors in E2E tests match component test ID attributes

**4d-2. Run Intermediate Quality Gates**

After each phase completes, run targeted checks with explicit validation:

```bash
# Build + unit tests (every phase):
npm run build
npm test

# E2E tests (later phases, when test files exist):
npm run test:e2e
```

**Explicit Quality Checks** (fail build if any are violated):

1. **Test IDs exist**: Every test ID referenced in E2E tests has a matching component attribute
   ```bash
   # Extract testids from tests, verify in components
   grep -r "getByTestId\|testId:" tests/e2e/{feature}/ | grep -oE '["'\''][^"'\'']+["'\'']' | sort -u
   ```

2. **No skipped tests**: No `test.skip()` or `.only()` in feature test files
   ```bash
   grep -r "test\.skip\|test\.only\|\.skip(" tests/e2e/{feature}/ | grep -v node_modules
   # FAIL if output is non-empty
   ```

3. **Imports resolve**: No module-not-found errors (covered by `npm run build`)

4. **Coverage complete**: All user-flow scenarios have corresponding test cases
   - Cross-reference flows-writer's scenarios with test-writer's test files
   - Each scenario should map to at least one `test()` block

If any check fails → message the team with specific errors before proceeding to next phase. Don't accumulate failures — fix each phase before starting the next.

If any check fails, message the team with specific errors before proceeding to next phase.

**4d-3. Detect Scope Creep**

After each phase, ask: "Did you modify any files outside your ownership map? If yes, list them."

Files outside scope = blocker. Require explanation or rollback before proceeding.

**4d-4. Coordinate Remaining Work**

- Spawn dependent teammates once their dependencies pass validation
- If a teammate modifies a file that a later teammate needs, message the later teammate with the relevant changes
- For Ralph teammates: check the worktree's PLAN.md for STUCK notes — these need manual triage

## Step 5: Integration and Validation

After ALL teammates have completed their work:

### 5a. Merge Ralph worktree branches

If any Ralph teammates were used, merge and clean up each one:

```bash
bash .ralph/cleanup.sh [teammate-name]
```

Repeat for each Ralph teammate. This merges the branch, removes the worktree, and shows a summary of completed/remaining/stuck tasks.

### 5b. Run the build-validator agent

Spawn the `build-validator` agent with:
- The **Shared Contracts** from the team-planner brief (test IDs and their expected locations)
- The **feature test file path(s)** (E2E spec files created by the test-writer)
- The **modified component file paths** (files created/modified by code teammates)

The agent runs:
- Build verification
- Unit tests
- E2E tests
- **Skipped test detection** (FAILS if any skipped tests found in feature tests)
- Shared contract verification (test IDs consistent across components, constants, specs)

Review the agent's **Build Validation Report**:

- **PASS** -> proceed to Step 5d (all gates green, no skipped tests)
- **FAIL** -> proceed to Step 5c with the specific failures from the report

**Important**: Treat skipped tests as failures. A test that skips is not testing anything. The agent will explicitly fail validation if skips are found.

### 5c. If validation fails — fix issues

Based on the build-validator report:

**For test ID mismatches** (most common):
- Identify which side is wrong (component vs. test constants vs. E2E test)
- Message the responsible teammate to fix it, or fix it yourself if it's a simple constant rename

**For skipped E2E tests:**
- The validator report will show which tests skipped and why
- Usually caused by test ID mismatches — fix those first, then re-run the validator

**For build or test failures:**
- Run an integration Ralph loop to auto-fix:
  1. Create a PLAN.md with the specific failures as tasks
  2. Run `loop.sh` with a low iteration cap (max 5 — if it can't fix in 5 tries, escalate to human)
  3. The integration Ralph loop gets a prompt with:
     - Summary of all teammate changes
     - The quality gates (build + test + e2e)
     - The error output from the validator report

If the integration Ralph loop also fails (hits max iterations with remaining failures):
- Analyze which teammate's work caused the failure
- For single-shot teammates: message them with the error
- For Ralph teammates: check their PLAN.md for STUCK notes
- If the failure is at an integration boundary, fix it yourself as the lead

After fixes, **re-run the build-validator agent** to confirm everything passes.

### 5d. If tests pass

Proceed to Step 6.

## Step 6: Report to User

Summarize the implementation:

1. **What was built** — feature overview + list of created/modified files
2. **Docs track results** — which documentation scenarios were added, which test files were created
3. **Code results** — what each code teammate delivered
4. **Test results** — build status, unit test count, E2E test count (include **ran vs. skipped** — e.g., "15 ran, 0 skipped")
5. **Contract verification** — confirm all shared contracts matched (test IDs consistent between components and tests)
6. **Next steps** — suggest committing and pushing, or running your project's ship workflow

## Important

- **Always run team-planner first** — don't plan the implementation yourself. The agent has the prompt engineering to produce good spawn prompts and file ownership maps.
- **Always get user approval** — show the plan before spawning any teammates. The user should see the team structure, execution modes, and file ownership before work begins.
- **Require plan approval for single-shot teammates** — each single-shot teammate should plan before implementing. Ralph teammates don't need plan approval — their PLAN.md IS the plan.
- **Docs track is non-negotiable** — every feature gets documentation updates (flows-writer) and test case updates (test-writer). These are always `single-shot`.
- **Respect file ownership** — if you notice two teammates touching the same file, stop and resolve the conflict before proceeding. The team-planner should have prevented this, but verify.
- **Clean up worktrees** — after Ralph teammates complete, always merge their branches and remove their worktrees. Don't leave orphaned worktrees.
- **Clean up the team** — after all work is complete and validated, clean up the agent team resources.
- **Don't do teammates' work** — as the lead, your job is coordination. If you notice yourself writing code, stop and spawn or message a teammate instead.
- **Monitor Ralph loops** — check remaining tasks periodically. If a Ralph teammate seems stuck (same task count across multiple checks), inspect their PLAN.md for STUCK notes.
- **Stay in scope** — only make changes described in the feature plan. Don't reorganize docs, rename unrelated files, or make "improvements" outside the plan. If you discover adjacent work, note it for a follow-up task.
- **Enforce execution modes** — if the brief specifies Ralph mode for a teammate, use Ralph mode. If tmux isn't available and you must fall back to single-shot, explicitly tell the user which teammates were downgraded and why.
- **Skipped E2E tests are failures** — a test that passes by skipping is not testing anything. The build-validator agent detects skips automatically, but if you're reviewing results manually, always check for skip counts.
- **Verify shared contracts via build-validator** — the build-validator agent handles contract verification (test IDs consistent across components, constants, and specs). Always spawn it at Step 5b rather than verifying manually — it's more thorough and catches mismatches that are easy to miss.
- **Intermediate quality gates catch issues early** — run build + test checks after each phase completes. Don't wait until the end to validate. This prevents cascading failures and unblocks next phases faster.
- **Scope creep detection is essential** — after each teammate completes, ask explicitly if they modified files outside their ownership map. Out-of-scope changes are blockers and must be reverted before proceeding.
- **Shared contracts validation before implementation** — ensure team-planner includes explicit checklists in spawn prompts. Teammates should validate contracts match before reporting done. Catch mismatches early.
