import 'package:flutter/material.dart';

class ConversationActionBar extends StatelessWidget {
  final String type;
  final bool muted;
  final bool canManageInvite;
  final bool isAdmin;
  final VoidCallback onToggleMute;
  final VoidCallback onSearch;
  final VoidCallback onInfo;
  final VoidCallback? onMembers;
  final VoidCallback? onInvite;
  final VoidCallback? onShare;
  final VoidCallback? onLeave;
  final VoidCallback? onSendPost;

  const ConversationActionBar({
    super.key,
    required this.type,
    required this.muted,
    required this.canManageInvite,
    required this.isAdmin,
    required this.onToggleMute,
    required this.onSearch,
    required this.onInfo,
    this.onMembers,
    this.onInvite,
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
      (icon: Icons.search_rounded, label: 'جستجو', action: onSearch, hint: null, selected: false),
      if (isChannel) ...[
        (icon: Icons.info_outline_rounded, label: 'اطلاعات کانال', action: onInfo, hint: null, selected: false),
        (icon: Icons.share_rounded, label: 'اشتراک‌گذاری', action: onShare, hint: onShare == null ? 'مجوز مدیریت لینک دعوت را ندارید.' : null, selected: false),
        if (isAdmin)
          (icon: Icons.edit_note_rounded, label: 'ارسال پست', action: onSendPost, hint: null, selected: false),
      ] else ...[
        (icon: Icons.people_alt_rounded, label: 'اعضا', action: onMembers, hint: onMembers == null ? 'اجازه مشاهده فهرست اعضا را ندارید.' : null, selected: false),
        (
          icon: Icons.link_rounded,
          label: 'لینک دعوت',
          action: canManageInvite ? onInvite : null,
          hint: canManageInvite ? null : 'مجوز ساخت یا باطل‌کردن لینک دعوت را ندارید.',
          selected: false,
        ),
        (icon: Icons.info_outline_rounded, label: 'اطلاعات گروه', action: onInfo, hint: null, selected: false),
      ],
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
      child: Container(
        height: 68,
        decoration: BoxDecoration(
          color: scheme.surface.withValues(alpha: .96),
          border: Border(top: BorderSide(color: scheme.outlineVariant.withValues(alpha: .55))),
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
                        Icon(
                          item.icon,
                          size: 21,
                          color: item.selected
                              ? scheme.primary
                              : (enabled ? scheme.onSurfaceVariant : Theme.of(context).disabledColor),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: scheme.onSurface),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
