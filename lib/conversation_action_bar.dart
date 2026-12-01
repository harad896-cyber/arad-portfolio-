import 'package:flutter/material.dart';

class ConversationActionBar extends StatelessWidget {
  final String type;
  final bool muted;
  final bool canAddMembers;
  final bool canCreateInvite;
  final VoidCallback onToggleMute;
  final VoidCallback onAddMembers;
  final VoidCallback onInvite;
  final VoidCallback onCopyLink;
  final VoidCallback onLeave;
  final VoidCallback onReport;

  const ConversationActionBar({
    super.key, required this.type, required this.muted, required this.canAddMembers,
    required this.canCreateInvite, required this.onToggleMute, required this.onAddMembers,
    required this.onInvite, required this.onCopyLink, required this.onLeave, required this.onReport,
  });

  @override
  Widget build(BuildContext context) {
    final isChannel = type == 'channel';
    final items = <({IconData icon, String label, VoidCallback action, bool enabled})>[
      (icon: muted ? Icons.notifications_active_rounded : Icons.notifications_off_rounded,
       label: muted ? 'فعال‌کردن اعلان' : 'بی‌صدا', action: onToggleMute, enabled: true),
      if (!isChannel && canAddMembers)
        (icon: Icons.person_add_alt_1_rounded, label: 'افزودن عضو', action: onAddMembers, enabled: true),
      if (canCreateInvite)
        (icon: Icons.link_rounded, label: 'لینک دعوت', action: onInvite, enabled: true),
      (icon: Icons.copy_rounded, label: 'کپی لینک', action: onCopyLink, enabled: canCreateInvite),
      (icon: Icons.logout_rounded, label: 'خروج', action: onLeave, enabled: true),
      (icon: Icons.flag_outlined, label: 'گزارش', action: onReport, enabled: true),
    ];
    return Container(
      height: 66,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface.withValues(alpha: .94),
        border: Border(top: BorderSide(color: Theme.of(context).dividerColor.withValues(alpha: .35))),
      ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 4),
        itemBuilder: (context, index) {
          final item = items[index];
          return SizedBox(width: 72, child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: item.enabled ? item.action : null,
            child: Opacity(opacity: item.enabled ? 1 : .35, child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(item.icon, size: 20, color: item.enabled ? Theme.of(context).colorScheme.primary : Theme.of(context).disabledColor),
                const SizedBox(height: 3),
                Text(item.label, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.onSurface)),
              ],
            )),
          ));
        },
      ),
    );
  }
}
