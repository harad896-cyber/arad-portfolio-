# GapResan unified architecture contract

This document is the integration contract for the existing Flutter/Dart application. It does not replace existing data or authorize destructive migrations.

## Single source of truth
- Supabase RPC/RLS is authoritative for membership, roles, message insertion, media storage, invitations, moderation and settings.
- Flutter permission snapshots are for UI affordances only. A hidden or disabled control is not a security boundary.
- `ConversationSecurityService` is the client gateway for permission snapshots and shared conversation operations.
- Unknown conversation types, roles, malformed RPC responses and missing permissions fail closed.

## Conversation boundaries
- Direct chats, groups and channels share message identity, ordering, delivery state, media transport, theme tokens and realtime lifecycle.
- Group and channel settings remain separate. Shared settings (reactions/comments) are exposed only through explicit shared-setting RPCs.
- Channel publication: owner/admin/publisher only, subject to server permission; subscribers are read-only except permitted reactions and explicitly enabled linked discussion.
- Group posting: owner/admin bypass; other members require explicit server permission.
- Group structural controls and administrator roster are owner-only. Admin capabilities are individually delegated by the owner.

## Data compatibility
- Preserve legacy message rows with nullable client_message_id/seq.
- Roll out sequence-based ordering behind the existing feature flag until reads, pagination and realtime reconciliation are fully wired.
- Do not drop/rename production columns or rewrite historical messages as part of UI integration.

## App composition
- Keep the current app entry point and route behavior stable while extracting domain modules incrementally.
- Avoid duplicate implementations: new work must extend the canonical module rather than create another v2 copy.
- Shared chat visual tokens live in chat_ui; shared conversation authorization interpretation lives in chat_core.
- Feature areas (auth/profile, chat, groups, channels, calls, media, notifications, settings) own their UI and depend on shared core contracts.

## Release gate
1. Flutter analyze passes.
2. Unit/widget tests pass, including role/permission matrix tests.
3. Supabase migrations are forward-only, reversible where practical, and data-preserving.
4. APK package id/signature are verified.
5. Install and launch smoke test passes on emulator.
6. A direct APK release is published only after all gates pass.
