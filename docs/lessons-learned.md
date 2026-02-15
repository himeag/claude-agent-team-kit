# Lessons Learned

These lessons come from production deployments — 10+ tasks across multiple parallel worktrees, with both single-shot and Ralph loop execution. Each lesson cost at least one failed iteration to discover.

## 1. Agents don't commit

**The problem:** Across 3 worktrees and ~9 opportunities, the agent committed its own changes exactly once. It stages reliably (`git add`) but almost never follows through with `git commit`.

**What we tried:** Stronger prompts, more turns (`--max-turns 30`), reordered instructions. Nothing worked consistently.

**The fix:** A post-agent safety net in `loop.sh` that auto-commits staged changes:

```bash
if ! git diff --cached --quiet; then
  git add PLAN.md
  git commit -m "ralph: auto-commit from iteration $ITERATION"
fi
```

This caught 7 of 8 uncommitted-but-staged changes.

**The lesson:** Use bash for mechanical reliability. Let the agent focus on the creative work it's good at (writing code, reading errors, making decisions). Don't fight the model on git housekeeping.

## 2. Shared contracts prevent the #1 integration failure

**The problem:** When two agents independently build a component and its test, they invent different identifiers. We saw `data-testid="inline-quick-add"` in the component and `data-testid="quick-add-inline"` in the test spec. Both reasonable. Neither matching.

**The fix:** The planner generates a Shared Contracts section with exact values, embedded in both agents' spawn prompts. See [shared-contracts-guide.md](shared-contracts-guide.md).

**The lesson:** Parallel agents need explicit coordination on shared boundaries. The smaller and more specific the contract, the better.

## 3. Skipped tests are silent failures

**The problem:** Playwright's `test.skip()` (and similar patterns in other frameworks) masks real problems. The test suite reports green — "15 passed, 3 skipped" — but those 3 skipped tests aren't testing anything.

**The fix:** Treat skipped tests as failures. The build-validator greps for skip patterns and fails validation if any are found in feature test files.

**The lesson:** "All tests pass" is not the same as "all tests ran."

## 4. Prompt structure matters more than content

**The problem:** A narrative prompt ("read the plan, find the next task, implement it, validate, and if everything passes, mark it done") was too easily deprioritized. When `npm run build` failed, the agent decided that wasn't its concern and marked tasks done anyway.

**The fix:** Numbered CRITICAL RULES with explicit negation:

```
CRITICAL RULES:
1. Find the first unchecked [ ] task.
2. Implement ONLY that task.
3. Run validation: npm run build && npm test
4. Do NOT mark [x] unless BOTH commands exit with code 0.
```

**The lesson:** Format is part of prompt engineering. Numbered rules > narrative prose. "Do NOT" > "if X, then Y."

## 5. Agents reorder tasks

**The problem:** "Find the first unchecked task" doesn't guarantee execution order. The agent picks tasks based on its own assessment, not list position.

**The fix:** Design plans with independent tasks by default. For true dependencies, use HARD STOP markers. Treat the task list as a menu, not a queue.

**The lesson:** If task ordering matters, enforce it structurally (HARD STOP, dependency annotations), not verbally ("do them in order").

## 6. `--allowedTools` is mandatory for unattended loops

**The problem:** `claude -p` respects the permission system. Without pre-approved tools, the agent pauses mid-iteration to ask "I need your approval to run npm run build." This defeats autonomous loops.

**The fix:** Add `--allowedTools` with exactly the tools the agent needs. Scope narrowly — `Bash(npm run build)` not `Bash(*)`.

**The lesson:** Scoped permissions are a feature. They prevent the agent from running unexpected commands while allowing autonomous operation for approved ones.

## 7. Worktrees need dependency installation

**The problem:** Git worktrees share `.git` history but NOT installed dependencies (`node_modules`, `.venv`, etc.). Every build/test command failed immediately. The agent couldn't validate, but marked tasks done anyway.

**The fix:** `loop.sh` auto-detects missing dependencies and installs them. Also runs a pre-flight build to confirm the baseline works.

**The lesson:** Always verify the build works before starting iterations. A worktree that can't build is worthless.

## 8. Bundler symlink restrictions

**The problem:** We tried symlinking `node_modules` from the main repo to save time. Turbopack (Next.js bundler) rejected it — "symlink is invalid, points outside filesystem root."

**The fix:** Full `npm ci` install per worktree (~30s, ~200MB each). Slower but works.

**The lesson:** Test your worktree setup with your actual build tool. Symlink shortcuts may not work.

## 9. Gitignored files don't exist in worktrees

**The problem:** `.env.local` (containing database credentials) is gitignored. Worktrees don't get it. Build fails during server-side rendering with "missing environment variables."

**The fix:** `loop.sh` auto-symlinks `.env.local` from the main repo. Unlike `node_modules`, env file symlinks work fine.

**The lesson:** Audit every gitignored file your build depends on. Common ones: `.env.local`, `.env.development.local`, credential files, local config.

## 10. `--max-turns 30` is needed

**The problem:** The full cycle (read plan → implement → build → test → mark done → git add → git commit) needs 10-15 turns minimum. Without explicit `--max-turns`, the agent may exit before completing the cycle.

**The fix:** Set `--max-turns 30` in the `claude -p` invocation.

**The lesson:** Count the minimum turns your agent needs for a full work cycle, then give it 2x that.

## 11. Worktree cleanup needs `--staged` flag

**The problem:** `git restore .` only resets the working tree from the index — it doesn't unstage files. After a failed run, staged changes from the first attempt survived into the second run.

**The fix:** Full reset: `git restore --staged --worktree .` plus re-copy PLAN.md from the original.

**The lesson:** `git restore` has three modes. You almost always want `--staged --worktree` for a full reset.

## 12. Pre-flight build errors need to be visible

**The problem:** Early versions of `loop.sh` swallowed build output (`> /dev/null 2>&1`). When the pre-flight build failed, the error message was "Build failed" with no hint of what went wrong.

**The fix:** Capture build output and show the last 20 lines on failure.

**The lesson:** Suppress output for success, show output for failure. Never swallow errors in automation scripts.

## 13. Scope creep is real

**The problem:** An agent teammate renamed documentation files across the entire project — outside its feature scope. The "improvement" was reasonable but created merge conflicts with other teammates.

**The fix:** Every spawn prompt now includes a Scope Guard:

```markdown
## Scope Guard
IN SCOPE: [list]
OUT OF SCOPE: [list — "Do NOT refactor unrelated code, rename files outside feature, etc."]
```

After each phase, the lead asks: "Did you modify files outside your ownership map?"

**The lesson:** Agents will "helpfully" improve things outside their scope unless explicitly told not to. Be specific about boundaries.

## 14. Ralph agents enter plan mode between turns

**The problem:** Ralph teammates in autonomous loops kept pausing to ask for plan approval between turns, breaking the continuous execution flow.

**The fix:** Add explicit "Continuous Execution Mode" instructions to all Ralph spawn prompts:

```markdown
**CRITICAL: Continuous Execution Mode**

You are running in a Ralph loop. Your PLAN.md is the complete specification. Execute all tasks continuously across multiple turns without pausing for approvals. Only stop if blocked by errors or missing information. Do NOT enter plan mode between turns.
```

**The lesson:** Explicit is better than implicit. The default Claude behavior is to plan before acting — Ralph loops need to override that explicitly.

## 15. Components cannot import from tests/

**The problem:** Frontend code teammates tried to import test ID constants: `import { TEST_IDS } from '@/tests/fixtures/test-ids'`. This caused build failures because the `@/` alias only maps to `src/`, and `tests/` is outside src.

**The fix:** Document the pattern in SKILL.md and team-planner:
- ✅ Components: hardcoded strings (`data-testid="panel"`)
- ✅ Tests: import constants (`import { TEST_IDS } from '@/tests/fixtures/test-ids'`)
- ❌ Components: NEVER import from tests/

**The lesson:** Path alias limitations aren't obvious to agents. Document patterns that seem "obvious" to humans but violate technical constraints.

## 16. Array indices break React list reconciliation

**The problem:** A streaming chat UI used array indices for list keys: `{messages.map((m, idx) => <div key={idx}>)}`. When new messages arrived via SSE, React couldn't reconcile properly — existing messages jumped around.

**The fix:** Add React Implementation Checklist to frontend teammate spawn prompts:
- List keys must use stable IDs (`item.id`), not array indices
- SSE/streaming requires stable keys for partial updates
- Optimistic updates should update local state immediately

**The lesson:** Framework-specific patterns need to be documented. Agents don't automatically know React reconciliation rules.

## 17. Test helpers prevent redundant debugging

**The problem:** The test-writer teammate spent multiple iterations debugging Supabase patterns (upsert vs delete, null handling, seed timing). Same patterns, rediscovered every feature.

**The fix:** Created `test-helper-templates.md` with ready-to-use patterns:
- API key state management (`setApiKey()`, `clearApiKey()`)
- Seed data patterns (upsert with null, seed at start not cleanup at end)
- SSE/streaming response helpers
- Optimistic update patterns

**The lesson:** Template files > narrative documentation. Agents can copy-paste working code faster than inferring patterns from prose.

## 18. Quality gates need explicit checks

**The problem:** TypeScript errors and skipped tests weren't caught until late in validation, causing cascading failures across teammates.

**The fix:** Added explicit quality checks to intermediate quality gates:
1. Test IDs exist (grep for test IDs in tests, verify in components)
2. No skipped tests (grep for `test.skip()` or `.only()`)
3. Imports resolve (covered by `npm run build`)
4. Coverage complete (scenarios map to test cases)

**The lesson:** "Run tests" is too vague. Spell out the specific failure modes you're checking for.

## 19. Team-planner briefs need structure

**The problem:** Vague team briefs led to coordinator failures: test IDs mismatched, teammates modified files outside their scope, coverage was incomplete.

**The fix:** Added Required Output Components to team-planner agent:
1. Shared Contracts with exact values
2. Scope Guard (IN/OUT lists) for each teammate
3. Self-Validation Checklist in spawn prompts
4. Blocking Conditions for test-writer (what makes tests skip)
5. Coverage Matrix (scenario → test file → test cases)

**The lesson:** Planning quality determines execution quality. A prescriptive brief prevents coordination failures that are expensive to fix during integration.
