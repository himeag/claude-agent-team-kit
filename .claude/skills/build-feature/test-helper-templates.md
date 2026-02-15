# Test Helper Templates

Ready-to-use E2E test helper patterns for common scenarios. Copy and adapt these to your feature tests.

---

## API Key State Management

For features requiring user-configured API keys (e.g., Claude API key for AI chat).

### Set API Key Helper

```typescript
async function setApiKey(page: Page, apiKey: string) {
  // Navigate to settings
  await page.goto('/profile');

  // Find API key input (update selector to match your UI)
  const input = page.getByTestId('claude-api-key-input');

  // Clear and set
  await input.clear();
  await input.fill(apiKey);

  // Save
  await page.getByTestId('save-api-key-button').click();

  // Wait for success confirmation
  await expect(page.getByText(/saved/i)).toBeVisible();
}
```

### Clear API Key Helper

```typescript
async function clearApiKey(page: Page) {
  await page.goto('/profile');

  const input = page.getByTestId('claude-api-key-input');
  await input.clear();

  await page.getByTestId('save-api-key-button').click();
  await expect(page.getByText(/saved/i)).toBeVisible();
}
```

### Usage in Tests

```typescript
test.describe('AI Chat', () => {
  test.beforeEach(async ({ page }) => {
    // Set API key for tests that need it
    await setApiKey(page, 'test-api-key-123');
  });

  test.afterEach(async ({ page }) => {
    // Clean up after each test
    await clearApiKey(page);
  });

  test('sends message when API key is configured', async ({ page }) => {
    await page.goto('/interests');
    // ... rest of test
  });
});
```

---

## Seed Test Data with Supabase

For features that need pre-existing data (interests, activities, etc).

### Seed Interests Helper

```typescript
import { createServerClient } from '@/lib/supabase/server';

async function seedInterests(userId: string, householdId: string) {
  const supabase = createServerClient();

  const interests = [
    {
      household_id: householdId,
      created_by: userId,
      type: 'camp',
      name: 'Soccer Camp',
      description: 'Summer soccer program',
      url: 'https://example.com/soccer',
      tags: ['sports', 'summer'],
    },
    {
      household_id: householdId,
      created_by: userId,
      type: 'restaurant',
      name: 'Pizza Place',
      description: 'Family-friendly pizza',
      url: null,
      tags: ['food'],
    },
  ];

  // Upsert (not delete) - use null for fields you want to clear
  const { data, error } = await supabase
    .from('interests')
    .upsert(interests, { onConflict: 'household_id,name' })
    .select();

  if (error) throw error;
  return data;
}
```

### Usage in Setup Script

Add to `scripts/seed-test-user.ts`:

```typescript
import { seedInterests } from './helpers/seed-interests';

async function main() {
  const user = await createTestUser();
  const household = await createHousehold(user.id);

  // Seed interests
  await seedInterests(user.id, household.id);

  console.log('✓ Seeded interests');
}
```

---

## Supabase Patterns

### ✅ DO: Use Upsert with Null

When updating data, use `upsert` with explicit `null` values for fields you want to clear:

```typescript
const { error } = await supabase
  .from('interests')
  .upsert({
    id: existingId,
    name: 'Updated Name',
    description: null, // Clear description
  });
```

### ❌ DON'T: Delete and Re-insert

This breaks foreign key references and triggers:

```typescript
// WRONG
await supabase.from('interests').delete().eq('id', id);
await supabase.from('interests').insert({ id, name: 'New Name' });
```

### ✅ DO: Seed at Start, Not Cleanup at End

Set up data in `beforeEach` or seed script, let RLS and cascade deletes handle cleanup:

```typescript
test.describe('Interests', () => {
  test.beforeEach(async () => {
    // Create test data
    await seedInterests(userId, householdId);
  });

  // NO afterEach cleanup needed - cascade deletes handle it
});
```

### ❌ DON'T: Manual Cleanup in afterEach

This causes race conditions and leaves orphaned data on test failure:

```typescript
// WRONG
test.afterEach(async () => {
  await supabase.from('interests').delete().eq('household_id', householdId);
});
```

---

## SSE/Streaming Response Helpers

For features with Server-Sent Events or streaming responses.

### Wait for Streaming to Complete

```typescript
async function waitForStreamComplete(page: Page, containerTestId: string) {
  // Wait for the streaming indicator to disappear
  await expect(
    page.getByTestId('streaming-indicator')
  ).not.toBeVisible({ timeout: 10000 });

  // Verify content is stable (no more updates)
  const initialContent = await page.getByTestId(containerTestId).textContent();
  await page.waitForTimeout(500); // Brief settle time
  const finalContent = await page.getByTestId(containerTestId).textContent();

  expect(finalContent).toBe(initialContent);
}
```

### Usage

```typescript
test('streams AI response', async ({ page }) => {
  await page.goto('/interests');

  await page.getByTestId('chat-input').fill('Find soccer camps');
  await page.getByTestId('send-button').click();

  // Wait for stream to complete
  await waitForStreamComplete(page, 'chat-messages');

  // Now verify content
  await expect(page.getByTestId('chat-messages')).toContainText('soccer');
});
```

---

## Form Submission with Optimistic Updates

For features with optimistic UI updates.

### Wait for Server Confirmation

```typescript
async function submitFormWithOptimistic(
  page: Page,
  formTestId: string,
  listTestId: string,
  expectedItemText: string
) {
  // Set up response listener BEFORE submitting
  const responsePromise = page.waitForResponse(
    response => response.url().includes('/api/interests') && response.status() === 200
  );

  // Submit form
  await page.getByTestId(formTestId).getByRole('button', { name: /save/i }).click();

  // Optimistic update shows immediately
  await expect(page.getByTestId(listTestId)).toContainText(expectedItemText);

  // Wait for server confirmation
  await responsePromise;

  // Verify stable state (optimistic → confirmed)
  await expect(page.getByTestId(listTestId)).toContainText(expectedItemText);
}
```

---

## Notes

- **Copy and adapt** — these are templates, not drop-in solutions. Adjust selectors and logic to your feature.
- **Seed at start** — create test data in setup scripts or `beforeEach`, not cleanup in `afterEach`.
- **Upsert > delete** — use upsert with null values instead of delete + insert.
- **Wait for real events** — use domain signals (API responses, streaming indicators) instead of arbitrary timeouts.
- **Reference existing tests** — check `tests/e2e/todo/`, `tests/e2e/shopping/` for more patterns.
