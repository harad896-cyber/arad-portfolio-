import 'dart:ui';

import 'package:flutter/material.dart';

class ConversationActionBar extends StatelessWidget {
  final String type;
  final bool muted;
  final bool canManageInvite;
  final bool canCopyInvite;
  final bool canAddMembers;
  final bool isAdmin;
  final VoidCallback onToggleMute;
  final VoidCallback onSearch;
  final VoidCallback onInfo;
  final VoidCallback? onMembers;
  final VoidCallback? onAddMembers;
  final VoidCallback? onInvite;
  final VoidCallback? onCopyLink;
  final VoidCallback? onReport;
  final VoidCallback? onShare;
  final VoidCallback? onLeave;
  final VoidCallback? onSendPost;

  const ConversationActionBar({
    super.key,
    required this.type,
    required this.muted,
    required this.canManageInvite,
    required this.canCopyInvite,
    required this.canAddMembers,
    required this.isAdmin,
    required this.onToggleMute,
    required this.onSearch,
    required this.onInfo,
    this.onMembers,
    this.onAddMembers,
    this.onInvite,
    this.onCopyLink,
    this.onReport,
    this.onShare,
    this.onLeave,
    this.onSendPost,
  });

  @override
  Widget build(BuildContext context) {
    final isChannel = type == 'channel';
    final scheme = Theme.of(context).colorScheme;
    final items = <({IconData icon, String label, VoidCallback? action, String? hint, bool selected})>[
      (
        icon: muted ? Icons.notifications_active_rounded : Icons.notifications_off_rounded,
        label: muted ? 'فعال‌کردن صدا' : 'بی‌صدا',
        action: onToggleMute,
        hint: null,
        selected: muted,
      ),
      if (!isChannel)
        (icon: Icons.search_rounded, label: 'جستجو', action: onSearch, hint: null, selected: false),
      if (isChannel && isAdmin) ...[
        // Channel subscribers never receive publishing controls here.
        // Keep management actions concise and make channel information discoverable.
        (icon: Icons.info_outline_rounded, label: 'اطلاعات کانال', action: onInfo, hint: null, selected: false),
        if (canManageInvite)
          (icon: Icons.link_rounded, label: 'مدیریت لینک دعوت', action: onInvite, hint: null, selected: false),
        if (canCopyInvite)
          (icon: Icons.copy_rounded, label: 'کپی لینک', action: onCopyLink, hint: null, selected: false),
        if (onShare != null)
          (icon: Icons.share_rounded, label: 'اشتراک‌گذاری', action: onShare, hint: null, selected: false),
      ] else ...[
        if (onMembers != null)
          (icon: Icons.people_alt_rounded, label: 'اعضا', action: onMembers, hint: null, selected: false),
        if (canAddMembers && onAddMembers != null)
          (icon: Icons.person_add_alt_1_rounded, label: 'افزودن عضو', action: onAddMembers, hint: null, selected: false),
        if (canManageInvite)
          (icon: Icons.link_rounded, label: 'مدیریت لینک دعوت', action: onInvite, hint: null, selected: false),
        if (canCopyInvite)
          (icon: Icons.copy_rounded, label: 'کپی لینک', action: onCopyLink, hint: null, selected: false),
        (icon: Icons.info_outline_rounded, label: 'اطلاعات گروه', action: onInfo, hint: null, selected: false),
        if (onShare != null)
          (icon: Icons.share_rounded, label: 'اشتراک‌گذاری', action: onShare, hint: null, selected: false),
      ],
      if (onReport != null && (!isChannel || isAdmin))
        (icon: Icons.flag_outlined, label: 'گزارش', action: onReport, hint: null, selected: false),
      if (!isChannel || isAdmin)
        (
          icon: Icons.logout_rounded,
          label: 'خروج',
          action: onLeave,
          hint: onLeave == null ? 'مالک ابتدا باید مالکیت را منتقل کند یا گفتگو را حذف کند.' : null,
          selected: false,
        ),
    ];

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 5, 10, 8),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(19),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
            child: Container(
              height: 66,
              decoration: BoxDecoration(
                color: scheme.surface.withValues(alpha: .70),
                borderRadius: BorderRadius.circular(19),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: .42),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: .07),
                    blurRadius: 16,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(width: 4),
                itemBuilder: (context, index) {
                  final item = items[index];
                  final enabled = item.action != null;
                  return SizedBox(
                    width: 76,
                    child: Tooltip(
                      message: item.hint ?? item.label,
                      child: Material(
                        color: item.selected
                            ? scheme.primary.withValues(alpha: .10)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(13),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(13),
                          onTap: item.action,
                          child: Opacity(
                            opacity: enabled ? 1 : .38,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  item.icon,
                                  size: 21,
                                  color: item.selected
                                      ? scheme.primary
                                      : (enabled
                                          ? scheme.onSurfaceVariant
                                          : Theme.of(context).disabledColor),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  item.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: scheme.onSurface,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
