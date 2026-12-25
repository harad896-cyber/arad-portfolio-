import 'package:flutter/material.dart';

/// Dark, RTL messenger home UI. Mock data is intentionally isolated so the
/// screen can later be connected to the existing conversation repository.
class GapresanHomePage extends StatefulWidget {
  const GapresanHomePage({
    super.key,
    this.onOpenConversation,
    this.onCreateConversation,
    this.onNavigate,
  });

  final ValueChanged<String>? onOpenConversation;
  final VoidCallback? onCreateConversation;
  final ValueChanged<int>? onNavigate;

  @override
  State<GapresanHomePage> createState() => _GapresanHomePageState();
}

class _GapresanHomePageState extends State<GapresanHomePage> {
  static const _bg = Color(0xFF10151D);
  static const _surface = Color(0xFF1A222D);
  static const _surface2 = Color(0xFF202B38);
  static const _blue = Color(0xFF3997F5);
  static const _muted = Color(0xFF8C9AAA);

  final _search = TextEditingController();
  int _tab = 1;
  int _bottom = 0;
  String _query = '';

  final List<_Story> _stories = const [
    _Story('استوری من', '', true, 0),
    _Story('بارینش', 'ب', false, 1),
    _Story('ساری', 'س', false, 2),
    _Story('بهاره', 'ب', false, 3),
    _Story('آرمان', 'آ', false, 4),
    _Story('مریم', 'م', false, 5),
    _Story('رضا', 'ر', false, 6),
  ];

  final List<_Chat> _chats = const [
    _Chat('گروه دوستان', 'پیام صوتی', '۱۹:۲۲', 'گ', unread: 4, voice: true, story: true),
    _Chat('سارا محمدی', 'سلام، فایل رو فرستادم', '۱۹:۰۸', 'س', verified: true, unread: 0, story: true, read: true),
    _Chat('تیم طراحی', 'طرح جدید آماده شد', '۱۸:۵۱', 'ط', unread: 1, muted: true),
    _Chat('کانال تکنولوژی', 'گزارش هفتگی منتشر شد', '۱۸:۲۶', 'ت', verified: true, unread: 0, read: true),
    _Chat('علی رضایی', 'فایل PDF', '۱۷:۴۰', 'ع', file: true, unread: 0, read: true),
    _Chat('خانواده', 'ممنون از همگی ❤️', '۱۶:۱۲', 'خ', unread: 2, muted: true),
    _Chat('نگار احمدی', 'عالیه، حتماً میام', 'دیروز', 'ن', unread: 0, read: true, story: true),
    _Chat('باشگاه کتاب', 'جلسه جمعه ساعت ۶', 'دیروز', 'ک', unread: 0),
  ];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _chats.where((c) {
      final matchesQuery = _query.isEmpty || c.name.contains(_query) || c.preview.contains(_query);
      final matchesTab = _tab == 1 ||
          (_tab == 2 && c.unread > 0) ||
          (_tab == 3 && c.name.contains('گروه')) ||
          (_tab == 4 && c.name.contains('کانال')) ||
          (_tab == 0);
      return matchesQuery && matchesTab;
    }).toList();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: _bg,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _AppHeader(surface: _surface, onMenu: _showMenu),
              Expanded(
                child: CustomScrollView(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                  slivers: [
                    SliverToBoxAdapter(child: _StoryRow(stories: _stories, surface: _surface)),
                    SliverToBoxAdapter(child: _SearchField(
                      controller: _search,
                      surface: _surface,
                      onChanged: (v) => setState(() => _query = v.trim()),
                    )),
                    SliverToBoxAdapter(child: _FilterTabs(selected: _tab, onSelected: (v) => setState(() => _tab = v))),
                    const SliverToBoxAdapter(child: _AdBanner(surface: _surface2)),
                    SliverToBoxAdapter(child: _ArchiveRow(onTap: () {})),
                    if (filtered.isEmpty)
                      const SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(child: Text('گفتگویی پیدا نشد', style: TextStyle(color: _muted))),
                      )
                    else
                      SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (context, index) => _ChatItem(
                            chat: filtered[index],
                            surface: _surface,
                            onTap: () => widget.onOpenConversation?.call(filtered[index].name),
                          ),
                          childCount: filtered.length,
                        ),
                      ),
                    const SliverToBoxAdapter(child: SizedBox(height: 18)),
                  ],
                ),
              ),
              _BottomNav(selected: _bottom, onSelected: (v) {
                setState(() => _bottom = v);
                widget.onNavigate?.call(v);
              }),
            ],
          ),
        ),
        floatingActionButton: Padding(
          padding: const EdgeInsets.only(bottom: 76),
          child: FloatingActionButton(
            onPressed: widget.onCreateConversation,
            backgroundColor: _blue,
            foregroundColor: Colors.white,
            elevation: 5,
            shape: const CircleBorder(),
            child: const Icon(Icons.add_rounded, size: 31),
          ),
        ),
        floatingActionButtonLocation: FloatingActionButtonLocation.startFloat,
      ),
    );
  }

  void _showMenu() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 12),
          Container(width: 38, height: 4, decoration: BoxDecoration(color: _muted.withOpacity(.5), borderRadius: BorderRadius.circular(4))),
          ListTile(leading: const Icon(Icons.settings_outlined, color: Colors.white70), title: const Text('تنظیمات', style: TextStyle(color: Colors.white)), onTap: () => Navigator.pop(context)),
          ListTile(leading: const Icon(Icons.bookmark_border, color: Colors.white70), title: const Text('پیام‌های ذخیره‌شده', style: TextStyle(color: Colors.white)), onTap: () => Navigator.pop(context)),
        ]),
      ),
    );
  }
}

class _AppHeader extends StatelessWidget {
  const _AppHeader({required this.surface, required this.onMenu});
  final Color surface;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
    child: Row(children: [
      const Icon(Icons.star_rounded, color: Color(0xFF58A6FF), size: 25),
      const SizedBox(width: 7),
      const Text('سروش+', style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -.3)),
      const Spacer(),
      Material(
        color: surface,
        borderRadius: BorderRadius.circular(13),
        child: InkWell(
          onTap: onMenu,
          borderRadius: BorderRadius.circular(13),
          child: const SizedBox(width: 42, height: 42, child: Icon(Icons.more_vert_rounded, color: Colors.white70)),
        ),
      ),
    ]),
  );
}

class _StoryRow extends StatelessWidget {
  const _StoryRow({required this.stories, required this.surface});
  final List<_Story> stories;
  final Color surface;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 112,
    child: ListView.separated(
      reverse: true,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      physics: const BouncingScrollPhysics(),
      scrollDirection: Axis.horizontal,
      itemCount: stories.length,
      separatorBuilder: (_, __) => const SizedBox(width: 13),
      itemBuilder: (context, index) {
        final story = stories[index];
        return SizedBox(
          width: 65,
          child: Column(children: [
            Stack(alignment: Alignment.bottomRight, children: [
              Container(
                width: 62, height: 62, padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: story.mine ? null : const LinearGradient(colors: [Color(0xFF36D399), Color(0xFF319BFA), Color(0xFF8B7BFA)]),
                  color: story.mine ? const Color(0xFF34465A) : null,
                ),
                child: Container(
                  decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF263747), border: Border.all(color: const Color(0xFF10151D), width: 2)),
                  child: Center(child: story.mine
                    ? const Icon(Icons.person_rounded, color: Colors.white70, size: 29)
                    : Text(story.initial, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 21))),
                ),
              ),
              if (story.mine)
                Container(
                  width: 23, height: 23,
                  decoration: BoxDecoration(color: const Color(0xFF2998FF), shape: BoxShape.circle, border: Border.all(color: const Color(0xFF10151D), width: 2)),
                  child: const Icon(Icons.add, color: Colors.white, size: 17),
                ),
            ]),
            const SizedBox(height: 6),
            Text(story.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFD4DCE5), fontSize: 11.5)),
          ]),
        );
      },
    ),
  );
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.surface, required this.onChanged});
  final TextEditingController controller;
  final Color surface;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(15, 7, 15, 12),
    child: TextField(
      controller: controller,
      onChanged: onChanged,
      textAlign: TextAlign.right,
      style: const TextStyle(color: Colors.white, fontSize: 14),
      decoration: InputDecoration(
        hintText: 'جستجوی گفتگوها',
        hintStyle: const TextStyle(color: Color(0xFF8391A1), fontSize: 14),
        filled: true, fillColor: surface,
        prefixIcon: const Icon(Icons.search_rounded, color: Color(0xFF91A0B1)),
        contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(40), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(40), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(40), borderSide: const BorderSide(color: Color(0xFF3997F5), width: 1)),
      ),
    ),
  );
}

class _FilterTabs extends StatelessWidget {
  const _FilterTabs({required this.selected, required this.onSelected});
  final int selected;
  final ValueChanged<int> onSelected;
  static const labels = ['مخاطبین', 'همه', 'شخصی', 'گروه‌ها', 'کانال‌ها'];

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: ListView.separated(
      reverse: true, scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      physics: const BouncingScrollPhysics(),
      itemCount: labels.length,
      separatorBuilder: (_, __) => const SizedBox(width: 7),
      itemBuilder: (context, i) {
        final active = selected == i;
        return InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: () => onSelected(i),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(color: active ? const Color(0xFF263D55) : Colors.transparent, borderRadius: BorderRadius.circular(22)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (i == 0) const Icon(Icons.contacts_outlined, size: 16, color: Color(0xFF9EADBD)),
              if (i == 3) const Icon(Icons.groups_outlined, size: 16, color: Color(0xFF9EADBD)),
              if (i == 4) const Icon(Icons.campaign_outlined, size: 16, color: Color(0xFF9EADBD)),
              if (i == 2) const Icon(Icons.person_outline, size: 16, color: Color(0xFF9EADBD)),
              if (i != 1) const SizedBox(width: 5),
              Text(labels[i], style: TextStyle(color: active ? const Color(0xFF72B8FF) : const Color(0xFFB5C0CC), fontSize: 13, fontWeight: active ? FontWeight.w700 : FontWeight.w500)),
              if (i == 2 || i == 3) ...[
                const SizedBox(width: 5),
                _CountBadge(text: i == 2 ? '۴۹' : '۱'),
              ],
            ]),
          ),
        );
      },
    ),
  );
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(color: const Color(0xFF34485D), borderRadius: BorderRadius.circular(10)),
    child: Text(text, style: const TextStyle(color: Color(0xFFDCEBFA), fontSize: 10, fontWeight: FontWeight.w700)),
  );
}

class _AdBanner extends StatelessWidget {
  const _AdBanner({required this.surface});
  final Color surface;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.fromLTRB(14, 7, 14, 11),
    padding: const EdgeInsets.all(12),
    height: 88,
    decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(17), border: Border.all(color: Colors.white.withOpacity(.035))),
    child: Stack(children: [
      Positioned(top: 0, left: 0, child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(color: const Color(0xFF354454), borderRadius: BorderRadius.circular(6)),
        child: const Text('آگهی', style: TextStyle(color: Color(0xFFBBC7D3), fontSize: 9)),
      )),
      Row(children: [
        Container(
          width: 52, height: 52,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(13), gradient: const LinearGradient(colors: [Color(0xFF6749C7), Color(0xFF2999E8)])),
          child: const Icon(Icons.sports_esports_rounded, color: Colors.white, size: 29),
        ),
        const SizedBox(width: 11),
        const Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('ماجراجویی جدید شروع کن!', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
          SizedBox(height: 5),
          Text('بازی کن و جایزه بگیر', style: TextStyle(color: Color(0xFF9EADBC), fontSize: 10.5)),
        ])),
        const SizedBox(width: 7),
        FilledButton(
          onPressed: () {},
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF318FE8), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 12), minimumSize: const Size(72, 36), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11))),
          child: const Text('شروع بازی', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
        ),
      ]),
    ]),
  );
}

class _ArchiveRow extends StatelessWidget {
  const _ArchiveRow({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
      child: Row(children: [
        const CircleAvatar(radius: 25, backgroundColor: Color(0xFF253342), child: Icon(Icons.archive_outlined, color: Color(0xFF9FB2C5), size: 22)),
        const SizedBox(width: 13),
        const Expanded(child: Text('گفتگوهای بایگانی شده', style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600))),
        const Icon(Icons.chevron_left_rounded, color: Color(0xFF718194), size: 20),
      ]),
    ),
  );
}

class _ChatItem extends StatelessWidget {
  const _ChatItem({required this.chat, required this.surface, required this.onTap});
  final _Chat chat;
  final Color surface;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      color: Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(children: [
        Stack(children: [
          Container(
            width: 54, height: 54, padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(shape: BoxShape.circle, gradient: chat.story ? const LinearGradient(colors: [Color(0xFF37D39C), Color(0xFF379DF5)]) : null),
            child: CircleAvatar(backgroundColor: const Color(0xFF2C3B4D), child: Text(chat.initial, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700))),
          ),
          if (chat.story) Positioned.fill(child: Padding(padding: const EdgeInsets.all(2), child: Container(decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF10151D), width: 2))))),
        ]),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Flexible(child: Text(chat.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700))),
            if (chat.verified) ...[const SizedBox(width: 4), const Icon(Icons.verified_rounded, color: Color(0xFF3997F5), size: 15)],
          ]),
          const SizedBox(height: 6),
          Row(children: [
            if (chat.voice) const Icon(Icons.mic_none_rounded, color: Color(0xFF8FA0B1), size: 15),
            if (chat.file) const Icon(Icons.insert_drive_file_outlined, color: Color(0xFF8FA0B1), size: 14),
            if (chat.voice || chat.file) const SizedBox(width: 4),
            Expanded(child: Text(chat.preview, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF8F9DAD), fontSize: 12))),
          ]),
        ])),
        const SizedBox(width: 8),
        SizedBox(width: 52, child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(chat.time, style: TextStyle(color: chat.unread > 0 ? const Color(0xFF64B1FF) : const Color(0xFF8291A1), fontSize: 10.5)),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            if (chat.muted) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.volume_off_rounded, color: Color(0xFF78899A), size: 14)),
            if (chat.unread > 0)
              Container(
                constraints: const BoxConstraints(minWidth: 19, minHeight: 19),
                padding: const EdgeInsets.symmetric(horizontal: 5),
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: Color(0xFF318FE8), shape: BoxShape.circle),
                child: Text(_persianNumber(chat.unread), style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
              )
            else if (chat.read)
              const Icon(Icons.done_all_rounded, color: Color(0xFF3997F5), size: 17),
          ]),
        ])),
      ]),
    ),
  );
}

class _BottomNav extends StatelessWidget {
  const _BottomNav({required this.selected, required this.onSelected});
  final int selected;
  final ValueChanged<int> onSelected;
  static const labels = ['گفتگوها', 'پست‌چین', 'هوشواره', 'خدمات', 'حساب من'];
  static const icons = [Icons.forum_rounded, Icons.dynamic_feed_outlined, Icons.auto_awesome_rounded, Icons.grid_view_rounded, Icons.account_circle_outlined];

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(color: Color(0xFF151C25), border: Border(top: BorderSide(color: Color(0xFF26313D), width: .6))),
    padding: EdgeInsets.only(left: 7, right: 7, top: 8, bottom: MediaQuery.of(context).padding.bottom > 0 ? 8 : 13),
    child: Row(children: List.generate(5, (i) {
      final active = selected == i;
      return Expanded(child: InkWell(
        onTap: () => onSelected(i),
        borderRadius: BorderRadius.circular(14),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 48, height: 29,
            decoration: BoxDecoration(color: active ? const Color(0xFF263D55) : Colors.transparent, borderRadius: BorderRadius.circular(18)),
            child: Icon(icons[i], size: 21, color: active ? const Color(0xFF69B5FF) : const Color(0xFF8291A1)),
          ),
          const SizedBox(height: 4),
          Text(labels[i], maxLines: 1, style: TextStyle(fontSize: 9.5, color: active ? const Color(0xFF72B8FF) : const Color(0xFF8997A7), fontWeight: active ? FontWeight.w700 : FontWeight.w500)),
        ]),
      ));
    })),
  );
}

class _Story {
  const _Story(this.name, this.initial, this.mine, this.seed);
  final String name, initial;
  final bool mine;
  final int seed;
}

class _Chat {
  const _Chat(this.name, this.preview, this.time, this.initial, {
    this.unread = 0, this.verified = false, this.muted = false,
    this.read = false, this.voice = false, this.file = false, this.story = false,
  });
  final String name, preview, time, initial;
  final int unread;
  final bool verified, muted, read, voice, file, story;
}

String _persianNumber(int value) {
  const digits = '۰۱۲۳۴۵۶۷۸۹';
  return value.toString().split('').map((d) => digits[int.parse(d)]).join();
}
