# Feature Plan: User Notification Preferences

**Status:** Planned
**Area:** User Settings / Notifications

## Problem Statement

Users have no control over which email notifications they receive. Every action (comment, mention, assignment) triggers an email. Power users with high-volume households report inbox fatigue, and some users have stopped checking notifications entirely.

## Recommended Approach

Add a notification preferences panel to the profile page that lets users toggle individual notification categories on/off. Store preferences as a JSONB column on the users table (avoids a separate preferences table for a simple boolean map). Check preferences at dispatch time — the notification service reads the user's preferences before sending.

## Scope

### In Scope
- Database migration: add `notification_preferences` JSONB column to `users` table
- NotificationPreferences component with toggle switches
- Integration into the profile page
- Preference-checking utility for the notification dispatch path
- E2E tests covering the preference toggle flow

### Out of Scope
- Push notification support (future feature)
- Per-household notification rules
- Notification history/log page
- Email template redesign

## Implementation Phases

### Phase 1: Database + Component
- Add migration with JSONB column and sensible defaults
- Create the NotificationPreferences component with toggles for: weekly digest, mentions, task assignments, task completions
- Each toggle reads/writes the JSONB column via Supabase

### Phase 2: Profile Integration
- Wire NotificationPreferences into the existing profile page
- Add a "Notifications" section below the current profile form
- Handle loading and error states

### Phase 3: Dispatch Integration
- Create `shouldNotify(userId, category)` utility
- Integrate into the existing notification dispatch path
- Add unit tests for the preference-checking logic

### Phase 4: E2E Tests
- Test toggling each preference on/off
- Test that preferences persist across page reloads
- Test default state for new users
