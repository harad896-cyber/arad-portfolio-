# Gapresan — Group and Channel Settings

This is a native Gapresan implementation. It does not reuse Soroush source code, assets, colors, or layouts.

## Separate application surfaces
- Group profile and member controls: lib/group_management.dart
- Channel management and publication controls: lib/channel_management.dart
- Channel creation form: ChannelCreatePage in lib/main.dart
- Shared permission-matrix viewer: lib/conversation_permission_matrix_page.dart
- Database enforcement: additive migrations in supabase/migrations/2026120512*.sql, 2026120513*.sql, and 20261205134500_track_group_member_inviter.sql and 20261205140000_preserve_partial_group_composer_access.sql

## Permission matrix

| Action | Owner | Admin | Moderator | Group member | Channel subscriber |
|---|---|---|---|---|---|
| Change group/channel owner settings | Yes | No | No | No | No |
| Publish in one-way channel | Yes | No | No | — | No |
| Publish in two-way channel | Yes | Yes | No | — | Yes |
| Group text | Yes | Yes | According to group policy | group_allow_member_text | — |
| Group media | Yes | Yes | According to group policy | group_allow_member_media | — |
| Group stickers/GIF | Yes | Yes | According to group policy | group_allow_member_stickers_gifs | — |
| Add members/subscribers | According to assigned rights | Per-admin override | Per-role rights | Only if granted | No |
| Remove group member | Yes | If granted | If granted | Only if added_by = auth.uid() | — |
| Change member role / appoint admin | Yes | No | No | No | No |
| Configure an individual admin | Yes | No | No | No | No |
| Create invite link | According to assigned rights | Per-admin override | Per-role rights | No by default | No |
| Configure channel ID, mode, external mapping | Yes | No | No | No | No |

The role matrix is supplemented by per-user permission overrides for each group administrator. The owner can independently allow or deny sending, media, adding/removing members, invite management, pinning, message deletion, group-info editing, muting, banning, viewing members, and reactions.

## Group behavior
- Database insert guard enforces a maximum of 500 members, including the owner.
- Group management has separate switches for member text, media/files, and stickers/GIF.
- Message insertion is checked by RLS and a database trigger; a hidden/disabled UI control is not the security boundary.
- Long-pressing a member opens role/removal actions. Removal by an ordinary member is limited server-side to members recorded with that actor as added_by.
- Sensitive role, permission, lock, and removal actions write audit records.

## Channel behavior
- Creation requires a unique ID of 6–64 lowercase ASCII characters matching ^[a-z0-9._]{6,64}$.
- The owner selects one-way or two-way publication at creation.
- In one-way mode, only the channel creator/owner can publish; appointed admins can manage only the controls granted to them.  In two-way mode, subscribers also receive send permissions through the server permission resolver, RLS policy, and message trigger.
- The channel owner can change its ID, mode, and external-mapping flag. These actions are audited.
- The external-mapping switch is a configuration flag only. Actual cross-messenger delivery still needs provider-specific adapters, credentials, webhook handling, and retry/monitoring; this change does not claim external delivery is complete.

## Test checklist

### Group
- [ ] Create a group and add members; the group can contain at most 500 total members, including the owner; the 501st is rejected.
- [ ] Turn off text only: ordinary members cannot send text, but can still send media/stickers if those switches remain on.
- [ ] Turn off media only: text and stickers still work; media/file insert is rejected by the database.
- [ ] Turn off stickers/GIF only: text and media still work; sticker/GIF insert is rejected.
- [ ] Owner promotes/demotes a member; a non-owner cannot promote, demote, or change an admin.
- [ ] Long-press a member; only permitted actions are shown.
- [ ] A normal member can remove a member they added, but cannot remove another member; owner/admin with removal permission can moderate.
- [ ] Group invite link is unavailable to unauthorized members.
- [ ] Audit rows are written for role changes, per-admin permission changes, lock changes, and removals.

### Channel
- [ ] Channel creation rejects missing/short/long/uppercase/invalid IDs and duplicate IDs.
- [ ] One-way channel rejects admin and subscriber text/media/sticker inserts at RLS/trigger level; only the creator can publish.
- [ ] Two-way channel permits subscriber text/media and continues to reserve management controls for owner/admin.
- [ ] Only the owner can edit ID, publication mode, and external-mapping flag.
- [ ] Channel settings and role changes write audit rows.
- [ ] Mapping flag is not treated as successful external delivery until provider adapters are configured and tested.

### Regression
- [ ] Existing groups and channels remain readable after migrations.
- [ ] Existing group messages and channel posts remain intact.
- [ ] Group permission changes do not affect channels, and channel mode changes do not affect groups.
- [ ] Flutter analyze, unit/widget tests, APK build, and Android emulator install/launch pass.

## Group settings storage

The group-level switches are stored independently in `public.group_settings`:

| Column | Purpose |
|---|---|
| `group_id` | References the group conversation |
| `permission_code` | One of the canonical group permission keys |
| `enabled` | Whether that group-level switch is enabled |
| `set_by` | Authenticated user who last changed it |
| `updated_at` | Last update timestamp |

The primary key is `(group_id, permission_code)`. Channel settings are not stored in this table. Changes go through `public.set_group_setting`, which validates that the target is a group, checks `EDIT_GROUP_INFO` on the server, and writes both group and security audit records. Direct client writes are denied by table grants and RLS.
