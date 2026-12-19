# GapResan Reliability & Product Upgrade Plan

> Scope: Project 2 / GapResan only. Work only on `feature/gapresan-dice-prototype`; do not touch Project 1 or `main`.
> This document records a source + production-backend audit and the acceptance criteria for the next implementation passes. It does not claim untested features are complete.

## Product direction

Build a calm, premium, responsive messenger with a recognizable visual identity rather than adding decorative effects everywhere.

- Visual system: deep ink / midnight base, controlled teal-green accent, clear light theme, consistent 16–20 px corner rhythm, high contrast, restrained blur and glow.
- Motion: short 140–220 ms transitions for navigation and message interactions; ambient wallpaper motion is slow and isolated behind a repaint boundary; respect reduced-motion / battery-saver preferences.
- Chat composition: distinct incoming/outgoing bubbles, compact timestamps, grouped messages, reply preview, reaction strip, clear sending / sent / delivered / read / failed states, and a persistent composer that does not jump when the keyboard opens.
- Navigation: separate, discoverable entry points for direct chats, groups, channels, contacts, saved messages, and account settings. Do not show group/channel admin controls in unrelated contact profiles.
- Performance: cache first, network refresh second; stable widget keys; avoid rebuilding the entire chat timeline for typing, reactions, or wallpaper animation.

## Verified current source state

- Flutter app; Supabase client; main chat/auth implementation is concentrated in `lib/main.dart`.
- Account profile editor is in `lib/profile_page.dart`. It already persists display name, username, bio, and avatar to `profiles`, and has local profile-cache fallback.
- `lib/account_security_page.dart` already implements change-email request and change-password with current-password validation. Profile page links to it under “ایمیل و رمز عبور”. Email changes require confirmation at the Supabase Auth layer.
- Email sign-up uses `signInWithOtp(shouldCreateUser: true)`, then `verifyOTP(type: email)`, then `PasswordSetupPage`. Password login uses `signInWithPassword`.
- `lib/channel_management.dart` already has an add-subscriber flow based on saved contacts and calls `add_channel_subscribers`; it also displays subscribers and exposes channel identity, invite, publishing, join-approval, reaction, visibility, auto-delete, and owner-delete controls.
- `lib/group_management.dart` already includes member addition, roles, removal, bans, moderation, and group settings.
- `lib/chat_background_page.dart` already includes image selection, color presets, animated preview, wallpaper styles and an effects toggle. The chat page uses `_AmbientChatGlow` and `ChatWallpaperPattern`.
- The chat page explicitly disables Scaffold keyboard resizing and animates keyboard inset itself. This interaction must be tested on real Android devices because two competing inset/scroll systems can create visible jumps.

## Production backend finding — blocks reliable email sign-up and recovery

The connected active Supabase project is the project whose ref is configured in the app's invite URL (`bkbdcqequyvubjmrbpqo`). Its Auth logs on 2026-11-29 show email OTP (`/otp`) and recovery (`/recover`) requests failing with SMTP error `535 5.7.8 Username and Password not accepted`, returning HTTP 500. Password-token logins also show successful HTTP 200 events.

This is a server-side SMTP credential/configuration failure, not something a Flutter UI change can repair. The Supabase project's SMTP provider credentials / app password must be corrected by the project owner, then verify a real OTP delivery and recovery email. Never place SMTP credentials or service-role keys in the mobile app or repository.

## Required implementation passes

### P0 — Auth and account reliability
- Validate sign-up -> OTP delivery -> OTP verification -> password setup -> profile bootstrap -> app entry as one end-to-end flow.
- Keep sign-in errors actionable; distinguish invalid credentials, expired OTP, rate limits, SMTP 535, network timeout, and stale refresh token.
- Verify profile bootstrap is idempotent and does not overwrite existing profile fields.
- Ensure account-security route is visible from profile settings and test email confirmation on both old and new inboxes.
- Test recovery deep link and password update after returning to the app.

### P0 — Stable chat and wallpaper
- Reproduce flicker on Android with: opening a chat, sending a message, receiving realtime messages, opening keyboard, switching app theme, changing wallpaper, and returning from background.
- Keep the chat route and timeline state stable; do not key the whole conversation by changing message count or transient state.
- Put ambient wallpaper animations behind `RepaintBoundary`; animate only wallpaper layers, never the message list or app bar.
- Persist wallpaper selection per account and render exactly the same pattern/image, tint, and motion in preview and real chat.
- Add a static mode and reduced-motion mode; no animated effects when disabled.
- Check for BoxDecoration color/gradient conflicts and avoid calling expensive image decode or theme-load work on every build.

### P1 — Clear conversation UX
- Message states: queued/offline, sending, sent, delivered, read, failed/retry.
- Natural bubble grouping, reply-to, edit, delete-for-me/delete-for-everyone, forward, pin, reactions, copy, select, report, and share.
- Voice recording: permission handling, cancel/lock, duration + waveform, preview, playback speed, and retry.
- Preserve draft and scroll position when leaving and reopening a conversation.
- Show precise loading, empty, offline, and retry states; never silently hide a failed action.

### P1 — Separate group and channel management
- Group page: member list, add members from contacts, admin roles and granular permissions, invite links, join requests, mute/restrict/ban, pinned items, and audit history.
- Channel page: subscriber list, add subscribers from contacts, public/private identity, invite links, admin list, post permissions, reactions, join approval, retention, and subscriber growth.
- Show these management entries only for the actual group/channel context and only to users authorized by the database.
- Verify owner/admin resolution against `created_by`, `conversation_members.role`, and `conversation_admins`; do not assume every contact is an admin.
- Confirm RPC authorization server-side. A hidden button is not a security boundary.

### P2 — Delight and retention
- Typing/presence with privacy controls; unread separators; chat folders; saved messages as a private self-chat.
- Search in chats and global search with filters for people, media, files, links, and dates.
- Stories/status, polls, scheduled messages, quiet hours, per-chat notification controls, and configurable read receipts.
- Accessibility: dynamic type, screen-reader labels, high contrast, RTL/LTR correctness, and reduced motion.
- Low-data mode, attachment size guidance, retry queue, and explicit offline status.

## Acceptance checklist

- [ ] New account receives a real OTP, verifies it, sets a password, and lands in the app with a profile row.
- [ ] Existing account can sign in, recover password, change password, and request/confirm email change.
- [ ] No secrets are committed; no service-role key is present in client code or history.
- [ ] Opening a conversation does not flash, remount the route, or reset the scroll position.
- [ ] Wallpaper preview and actual chat render the same selected theme; toggling effects does not rebuild the timeline.
- [ ] Group admin controls appear only in group contexts and reflect server permissions.
- [ ] Channel add-subscriber action adds a selected contact through the authorized RPC and refreshes the subscriber count.
- [ ] Offline message is visibly queued, survives app restart, and is reconciled once online without duplicates.
- [ ] Android release build installs and opens; GitHub Actions build is green; version and artifact checksum are recorded.
- [ ] Regression test covers RTL, keyboard open/close, background/foreground, weak network, and app restart.

## Release discipline

Do not call a feature “done” because its page or button exists. Require a successful database operation, a visible state change, an error path, and an Android test. Do not ship a release APK until the CI build is green and the artifact is verified.
