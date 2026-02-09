# Plan: Add Email Notification Preferences

## Validation
Run after every task. All must pass before marking [x].
- `npm run build`
- `npm test`

## Tasks
- [ ] Add `notification_preferences` column to users table — `supabase/migrations/` — Create migration adding JSONB column with default `{"email_weekly": true, "email_mentions": true}`
- [ ] Create NotificationPreferences component — `src/components/notification-preferences.tsx` — Form with toggle switches for each preference, reads/writes via Supabase query
- [ ] Wire component into profile page — `src/app/profile/page.tsx:45` — Import and render NotificationPreferences below the existing profile form
- [ ] **HARD STOP** — Add email dispatch logic — `src/lib/notifications.ts` — Create utility that checks preferences before sending. This touches the email pipeline — review before continuing
- [ ] Add unit tests for preference checking — `tests/unit/notifications.test.ts` — Test that dispatch respects each preference flag

## Completed
(agent moves checked items here)
