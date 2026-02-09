# Shared Contracts Guide

## The Problem

When two AI agents independently build a component and its test, they will invent different identifiers. Guaranteed.

Real example from production:
- Code teammate created `data-testid="inline-quick-add"`
- Test teammate referenced `data-testid="quick-add-inline"`

Both are reasonable names. Neither matches.

This is the #1 cause of integration failures in agent team workflows. It's not a bug — it's an inherent consequence of parallel development without explicit coordination.

## The Solution: Shared Contracts

A shared contract is an explicit, exact set of values that two or more teammates must use. The team-planner defines them before any teammate starts work, and embeds them in each relevant teammate's spawn prompt.

### Types of Contracts

**1. Test IDs** (most common)

When a code teammate creates components with test identifiers and the test-writer references them in tests:

```markdown
#### Test IDs: NotificationPreferences

| Element | Test ID | Used by |
|---------|---------|---------|
| Container | `notification-preferences` | preferences-ui, test-writer |
| Weekly toggle | `pref-toggle-email-weekly` | preferences-ui, test-writer |
| Mentions toggle | `pref-toggle-email-mentions` | preferences-ui, test-writer |
```

**2. Prop Interfaces**

When one teammate creates a component and another consumes it:

```markdown
#### Props: NotificationToggle

```typescript
interface NotificationToggleProps {
  category: 'email_weekly' | 'email_mentions' | 'email_assignments' | 'email_completions';
  enabled: boolean;
  onToggle: (category: string, enabled: boolean) => void;
}
```

Include in spawn prompts for: preferences-ui, profile-page-integration
```

**3. API/Function Contracts**

When one teammate creates a utility and another calls it:

```markdown
#### Function: shouldNotify

```typescript
async function shouldNotify(userId: string, category: string): Promise<boolean>
```

Include in spawn prompts for: dispatch-logic, notification-sender
```

## Rules

1. **Every test ID that a test references must appear in a shared contract.** No exceptions.

2. **Contract values must be included verbatim** in both the creating and consuming teammate's spawn prompts. Don't paraphrase or summarize — copy the exact table.

3. **Only define IDs for elements that will actually exist.** If the component uses Enter-to-submit (no button), don't define a submit button test ID. This seems obvious but is a common mistake — the planner imagines a UI that doesn't match the implementation.

4. **Follow your project's existing convention.** If existing test IDs use a `view-element` pattern (e.g., `todo-card-checkbox`), new IDs should follow the same pattern.

5. **The team-planner defines contracts, not teammates.** Teammates should never invent new test IDs outside the contract. If they need one that wasn't defined, they should flag it rather than making one up.

## Verification

The build-validator agent checks contracts automatically:

1. Greps component files for each test ID value
2. Greps the test ID constants file for the same value
3. Greps test files for the constant reference
4. Reports any mismatches

If any ID exists in one location but not all three, the validation fails with a specific mismatch report.

## Common Mistakes

**Dead test IDs:** Defining IDs for elements that don't exist in the final component. Usually happens when the planner assumes a UI pattern (like a submit button) that the implementation doesn't use.

**Convention mismatch:** The contract defines `quick-add-button` but the project convention prefixes with the view name: `todo-quick-add-button`. The team-planner should check existing conventions before defining new IDs.

**Partial embedding:** The contract is defined in the brief but only included in one teammate's spawn prompt, not both. Both the creator and consumer need the exact same table.
