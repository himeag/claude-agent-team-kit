# Agent Instructions

## Validation Commands

Run these after every task. All must pass before marking a task [x].

```bash
npm run build        # CUSTOMIZE: your build command (e.g., cargo build, go build ./...)
npm test             # CUSTOMIZE: your test command (e.g., pytest, cargo test)
```

## Code Guidelines

- Follow existing patterns in the codebase — match the style of surrounding code
- Do not add new dependencies without explicit justification in PLAN.md
- Keep changes minimal — fix the specific issue described in the task
- Do not refactor surrounding code, add comments to unchanged code, or "improve" unrelated logic
- Do not modify test files unless the task specifically requires it

## File References

<!-- CUSTOMIZE: List the key files for your current feature/fix campaign.
     This helps the agent navigate without wasting turns searching.

Example:
- `src/components/auth-form.tsx` — Login/signup form component
- `src/lib/auth.ts` — Authentication utilities
- `src/app/api/auth/route.ts` — Auth API endpoint
-->

## Stuck Protocol

If tests or build fail 3 times on the same issue:
1. Add a `STUCK:` note to the task in PLAN.md describing the blocker
2. Move to the next unchecked task
3. Do NOT disable tests, loosen types, or add suppression comments
