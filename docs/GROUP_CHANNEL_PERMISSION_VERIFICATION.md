# GapResan group/channel permission verification

Last verified: 2026-12-05
Supabase project: active project used by GapResan
Git branch: `feature/gapresan-dice-prototype`

## Implemented backend contract

- Group roles: `owner`, `admin`, `member` (legacy `moderator` rows are retained for compatibility).
- Channel roles: `owner`, `admin`, `publisher`, `subscriber` (legacy `moderator` rows are retained but are not silently converted).
- `guest` is a non-member; it is not stored in `conversation_members`.
- Channel subscribers cannot publish posts in either `one_way` or `two_way` mode.
- Channel comments are separate writes in `channel_post_comments`; they require a two-way channel, enabled comments, membership, and the `comment` permission.
- Publisher can publish text/media and edit their own channel post; publisher cannot add/remove admins, cross-post, delete the channel, or change channel settings.
- Only owner can add/remove admins and use cross-post/delete-channel capabilities. Admin can appoint/remove publishers but cannot demote/remove another admin.
- A valid private invite link permits joining when approval is disabled. When link-level or chat-level approval is enabled, join requests remain pending.
- Owner cannot leave without transferring ownership or deleting the conversation.
- Per-chat feature switches are in `group_settings` and `channel_settings`. Disabling a switch blocks non-owner roles; owner retains owner-level access.
- Unified sensitive-action audit rows are stored in `conversation_action_audit` with `user_id`, `action`, `target`, `timestamp`, `result`, and `details`. Existing audit tables are preserved.

## Enforcement paths

- `public.conversation_actor_role(uuid,uuid)`: authoritative role resolution.
- `public.has_conversation_permission(uuid,text,uuid)`: canonical text-key permission resolver used by RLS and UI access RPCs.
- `private.has_conversation_permission(uuid,conversation_permission_v2,uuid)`: legacy enum permission resolver retained for older RPCs.
- `private.enforce_conversation_posting_rules()`: message INSERT trigger; rejects unauthorized posts with SQLSTATE `42501`.
- `private.enforce_channel_comment_rules()`: channel comment INSERT trigger.
- `private.set_channel_member_role_impl(uuid,uuid,text)`: channel role assignment, including Publisher.
- `public.set_conversation_role_permission(uuid,text,text,boolean)`: scoped role-permission writes.
- `public.set_chat_permission_setting(uuid,text,boolean)`: owner/admin write path for independent group/channel switches.
- RLS on `messages` and `channel_post_comments` also enforces the permission checks; UI visibility is not the security boundary.

## Live database smoke tests executed

All mutating checks were run in explicit transactions and rolled back. The tests below used existing test conversations and test accounts in this Supabase project; they do not constitute a full Android UI test.

| Test | Result | Evidence |
|---|---|---|
| Group admin effective permissions | PASS | Admin returned true for invite, pin, remove, and mention-all |
| Group member restricted permissions | PASS | Member returned false for invite creation and role change |
| Group lock / per-chat send switch | PASS | Member message INSERT rejected with `42501` / `group_messages_locked` |
| Direct member invite attempt | PASS | RPC rejected with `create_invite_not_permitted` |
| Direct member role-permission change | PASS | RPC rejected with `permission_denied` |
| Member removes someone they did not invite | PASS | RPC rejected with `remove_only_members_you_added` |
| Owner leaves group | PASS | RPC rejected with `owner_must_transfer_or_delete` |
| Removed member loses message visibility | PASS | Member removal succeeded in rollback transaction; subsequent permission check was false and RLS message SELECT returned zero rows |
| Private valid invite, approval off | PASS | Second account joined and received role `member` |
| Revoked invite reused | PASS | Join RPC rejected with `invite_invalid` |
| Channel one-way subscriber post | PASS | INSERT rejected with `42501` / `channel_publisher_only` |
| Channel two-way subscriber post | PASS | INSERT rejected with `42501` / `channel_publisher_only` |
| Publisher post | PASS | Publisher INSERT succeeded inside rollback transaction |
| Publisher cannot add admin | PASS | Effective `add_admin` permission false |
| Admin appoints Publisher | PASS | Role RPC accepted admin -> publisher assignment |
| Admin cannot demote another admin | PASS | RPC rejected with `only_owner_can_remove_channel_admin` |
| Cross-post | PASS | Owner true; admin and publisher false |
| Channel ID uppercase and short ID | PASS | Both rejected with `invalid_channel_id` |
| Valid channel ID | PASS | Lowercase valid ID accepted inside rollback transaction |
| Two-way comment enabled | PASS | Subscriber comment INSERT succeeded inside rollback transaction |
| Comment switch disabled | PASS | Subscriber comment INSERT rejected |
| Admin cannot change owner-only cross-post switch | PASS | Setting RPC rejected with `only_owner_can_configure_channel_staff_and_cross_post` |
| Publisher edits own post | PASS | UPDATE succeeded |
| Subscriber edits publisher post | PASS | RLS left the original post unchanged |
| Audit and settings table | PASS | Setting RPC created group_settings row and audit event |

PostgreSQL SQLSTATE `42501` is the authorization-denied code. PostgREST exposes insufficient-privilege failures as HTTP 403; the smoke tests exercised the database/RLS path, not a separately captured raw HTTP response.

## Android / UI validation

- Updated Flutter UI code adds the Publisher role to channel management and separates group/channel permission lists.
- The permission matrix now reads independent per-chat switches and writes them through `set_chat_permission_setting`.
- The channel ID field no longer lowercases user input before sending it to the server; uppercase input is rejected by the database validator.
- The channel two-way explanation now states that subscribers comment rather than publish posts.
- UI visibility was not manually tapped through on a physical Android phone during this verification. GitHub Actions must pass analyze, tests, APK build, and emulator install before distributing a new APK.

## Migrations added

- `20261206100000_complete_group_channel_permission_enforcement.sql`
- `20261206103000_fix_publisher_permission_resolver.sql`
- `20261206110000_validate_role_permission_matrix.sql`
- `20261206120000_align_permission_matrix_rpc.sql`
- `20261206123000_fix_permission_matrix_switch_defaults.sql`
- `20261206130000_use_public_permission_gate_for_channel_comments.sql`
- `20261206140000_enforce_exact_permissions_and_owner_staff_controls.sql`
- `20261206150000_fix_settings_and_audit_read_policies.sql`
- `20261206160000_keep_owner_above_chat_permission_switches.sql`
- `20261206170000_allow_private_invite_link_join_without_extra_approval.sql`
- `20261206180000_enforce_channel_own_message_edit_permission.sql`
- `20261206190000_restrict_owner_only_setting_toggles.sql`

These SQL changes were applied to the connected Supabase database, mirrored in GitHub migration files, and then registered in Supabase migration history through the migration runner. The latest two migration records were also applied through that runner after the earlier SQL smoke checks.
