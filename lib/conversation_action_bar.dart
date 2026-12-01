import 'package:flutter/material.dart';

class ConversationActionBar extends StatelessWidget {
  final String type;
  final bool muted;
  final bool canCreateInvite;
  final bool isAdmin;
  final VoidCallback onToggleMute;
  final VoidCallback onInvite;
  final VoidCallback? onLeave;
  final VoidCallback onSearch;
  final VoidCallback onInfo;
  final VoidCallback? onMembers;
  final VoidCallback? onShare;
  final VoidCallback? onSendPost;
  final VoidCallback onCopyLink;
  final VoidCallback onReport;

  const ConversationActionBar({
    super.key,
    required this.type,
    required this.muted,
    required this.canCreateInvite,
    required this.isAdmin,
    required this.onToggleMute,
    required this.onInvite,
    required this.onLeave,
    required this.onSearch,
    required this.onInfo,
    this.onMembers,
    this.onShare,
    this.onSendPost,
    required this.onCopyLink,
    required this.onReport,
  });

  @override
  Widget build(BuildContext context) {
    final isChannel = type == 'channel';
    final items = <({IconData icon, String label, VoidCallback? action, String? hint, bool selected})>[
      (icon: muted ? Icons.notifications_active_rounded : Icons.notifications_off_rounded,
       label: muted ? 'فعال‌کردن صدا' : 'بی‌صدا', action: onToggleMute, hint: null, selected: muted),
      (icon: Icons.search_rounded, label: 'جستجو', action: onSearch, hint: null, selected: false),
      if (isChannel) ...[
        (icon: Icons.info_outline_rounded, label: 'اطلاعات کانال', action: onInfo, hint: null, selected: false),
        (icon: Icons.share_rounded, label: 'اشتراک‌گذاری', action: onShare, hint: null, selected: false),
        if (canCreateInvite)
          (icon: Icons.link_rounded, label: 'لینک دعوت', action: onInvite, hint: null, selected: false),
        if (isAdmin)
          (icon: Icons.edit_note_rounded, label: 'ارسال پست', action: onSendPost, hint: null, selected: false),
      ] else ...[
        if (onMembers != null)
          (icon: Icons.person_add_alt_1_rounded, label: 'افزودن عضو', action: onMembers, hint: null, selected: false),
        (icon: Icons.link_rounded, label: 'لینک دعوت', action: canCreateInvite ? onInvite : null,
         hint: canCreateInvite ? null : 'طبق مجوزهای گروه، اجازه ساخت لینک دعوت ندارید.', selected: false),
        (icon: Icons.info_outline_rounded, label: 'اطلاعات گروه', action: onInfo, hint: null, selected: false),
      ],
      (icon: Icons.copy_rounded, label: 'کپی لینک', action: onCopyLink, hint: null, selected: false),
      (icon: Icons.flag_outlined, label: 'گزارش', action: onReport, hint: null, selected: false),
      (icon: Icons.logout_rounded, label: 'خروج', action: onLeave, hint: null, selected: false),
    ];

    return Container(
      height: 68,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface.withValues(alpha: .96),
        border: Border(top: BorderSide(color: Theme.of(context).dividerColor.withValues(alpha: .35))),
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
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: item.action,
                child: Opacity(
                  opacity: enabled ? 1 : .38,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(item.icon, size: 21,
                        color: item.selected ? Theme.of(context).colorScheme.primary :
                          (enabled ? Theme.of(context).colorScheme.onSurfaceVariant : Theme.of(context).disabledColor)),
                      const SizedBox(height: 3),
                      Text(item.label, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700,
                          color: Theme.of(context).colorScheme.onSurface)),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
