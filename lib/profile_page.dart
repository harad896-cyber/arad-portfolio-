import 'dart:async';
import 'chat_core/profile_validation.dart';
import 'dart:convert';
import 'dart:ui';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image/image.dart' as img;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'main.dart' show supabase, showMsg, appTheme, avatar, rememberedAccountEmails, rememberCurrentSession, LoginPage, ContactsToolsPage, ProfessionalSettingsPage;
import 'saved_messages_page.dart' show SavedMessagesPage, SavedMessagesIdentityMark;
import 'profile/public_user_profile_page.dart';
import 'profile/profile_realtime_sync.dart';
import 'profile/profile_shared_media_tabs.dart';
import 'owner_admin_page.dart';
import 'chat_background_page.dart';
import 'polish_widgets.dart';
import 'profile_live_background.dart';

const _profileSecureAccounts = FlutterSecureStorage();

class _ProfileAvatarResolutionEntry {
  _ProfileAvatarResolutionEntry(this.future, this.expiresAt);

  final Future<String> future;
  DateTime expiresAt;
}

// Keep signed and denied avatar lookups per viewer. A private profile photo
// that the viewer cannot access must not trigger a new Storage request every
// time the profile rebuilds or receives a realtime update.
final Map<String, _ProfileAvatarResolutionEntry> _profileAvatarResolutionCache =
    <String, _ProfileAvatarResolutionEntry>{};

class ProfilePage extends StatefulWidget {
  final VoidCallback? onOpenContacts;
  const ProfilePage({super.key, this.onOpenContacts});
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  Map<String, dynamic> profile = {};
  bool loading = true;
  bool saving = false;
  final name = TextEditingController();
  final username = TextEditingController();
  final bio = TextEditingController();
  final profileStatus = TextEditingController();
  final statusEmoji = TextEditingController();
  final nameEmoji = TextEditingController();
  ImageProvider? avatarImage;
  StreamSubscription<AuthState>? _profileAuthSubscription;
  final ProfileRealtimeSync _profileSync = ProfileRealtimeSync(supabase);
  String? _observedProfileUserId;
  int _profileLoadGeneration = 0;
  bool _profileTopGlowVisible = true;

  @override
  void initState() {
    super.initState();
    _observedProfileUserId = supabase.auth.currentUser?.id;
    final profileUserId = _observedProfileUserId;
    if (profileUserId != null) {
      _profileSync.bind(channelName: 'self-profile-$profileUserId', profileIds: [profileUserId], onUpdate: _applyRealtimeProfileUpdate);
    }
    loadProfile();
    // If the auth session is restored or refreshed after the profile page
    // opens, retry profile loading for that authenticated account.
    _profileAuthSubscription = supabase.auth.onAuthStateChange.listen((state) {
      final nextUserId = state.session?.user.id;
      if (nextUserId == null) {
        if (state.event == AuthChangeEvent.signedOut) {
          _observedProfileUserId = null;
          _profileSync.bind(
            channelName: 'self-profile-signed-out',
            profileIds: const [],
            onUpdate: _applyRealtimeProfileUpdate,
          );
          _profileLoadGeneration++;
          if (mounted) {
            setState(() {
              profile = {};
              avatarImage = null;
              loading = false;
              saving = false;
              name.clear();
              username.clear();
              bio.clear();
              profileStatus.clear();
              statusEmoji.clear();
              nameEmoji.clear();
            });
          }
        }
        return;
      }
      if (nextUserId != _observedProfileUserId ||
          state.event == AuthChangeEvent.signedIn ||
          state.event == AuthChangeEvent.tokenRefreshed) {
        final accountChanged = nextUserId != _observedProfileUserId;
        _observedProfileUserId = nextUserId;
        if (accountChanged && mounted) {
          // Never let one account's cached name, bio or avatar flash in the
          // next account's editor while its own profile is loading.
          setState(() {
            profile = {};
            avatarImage = null;
            loading = true;
            saving = false;
            name.clear();
            username.clear();
            bio.clear();
            profileStatus.clear();
            statusEmoji.clear();
            nameEmoji.clear();
          });
        }
        _profileSync.bind(
          channelName: 'self-profile-$nextUserId',
          profileIds: [nextUserId],
          onUpdate: _applyRealtimeProfileUpdate,
        );
        loadProfile();
      }
    });
  }

  void _applyRealtimeProfileUpdate(Map<String, dynamic> row) {
    final uid = supabase.auth.currentUser?.id;
    if (uid == null || row['id']?.toString() != uid || !mounted) return;
    profile = <String, dynamic>{...profile, ...row};
    name.text = '${profile['display_name'] ?? profile['full_name'] ?? ''}';
    username.text = '${profile['username'] ?? ''}';
    bio.text = '${profile['bio'] ?? ''}';
    profileStatus.text = '${profile['profile_status'] ?? ''}';
    statusEmoji.text = '${profile['status_emoji'] ?? ''}';
    nameEmoji.text = '${profile['name_emoji'] ?? ''}';
    final rawAvatar = '${profile['avatar_url'] ?? ''}'.trim();
    setState(() { if (rawAvatar.isEmpty || rawAvatar.startsWith('emoji:')) avatarImage = null; });
    if (rawAvatar.isNotEmpty && !rawAvatar.startsWith('emoji:')) {
      unawaited(() async {
        final resolved = await _resolveProfileAvatarUrl(rawAvatar, uid);
        if (!mounted || '${profile['avatar_url'] ?? ''}'.trim() != rawAvatar) return;
        setState(() => avatarImage = resolved.isEmpty ? null : CachedNetworkImageProvider(resolved));
      }());
    }
  }
  @override
  void dispose() {
    _profileAuthSubscription?.cancel();
    _profileSync.dispose();
    name.dispose();
    username.dispose();
    bio.dispose();
    profileStatus.dispose();
    statusEmoji.dispose();
    nameEmoji.dispose();
    super.dispose();
  }

  /// Resolve profile avatar values saved as a URL or a legacy Storage object path.
  /// Profile avatars live in a private bucket and must be loaded with a
  /// short-lived signed URL; legacy public/OAuth URLs remain unchanged.
  Future<String> _resolveProfileAvatarUrl(String rawValue, String userId) async {
    final raw = rawValue.trim();
    if (raw.isEmpty || raw.startsWith('emoji:')) return '';
    final uri = Uri.tryParse(raw);
    String objectPath = '';
    const bucket = 'profile-avatars';

    if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) {
      final segments = uri.pathSegments;
      final privateIndex = segments.indexOf(bucket);
      if (privateIndex >= 0 && privateIndex + 1 < segments.length) {
        objectPath = segments.skip(privateIndex + 1).join('/');
      } else {
        // عکس‌های قدیمی و عکس‌های OAuth همچنان از مسیر قبلی قابل نمایش‌اند.
        return raw;
      }
    } else {
      objectPath = raw
          .replaceFirst(RegExp(r'^/?profile-avatars/'), '')
          .split('?')
          .first
          .trim();
    }

    if (objectPath.isEmpty) objectPath = '$userId/avatar.jpg';

    // A signed URL is viewer-specific because Storage enforces each profile's
    // photo-visibility setting. Never share this cache across accounts.
    final viewerId = supabase.auth.currentUser?.id ?? 'guest';
    final cacheKey = '$viewerId:$bucket:$objectPath';
    final now = DateTime.now();
    final cached = _profileAvatarResolutionCache[cacheKey];
    if (cached != null && cached.expiresAt.isAfter(now)) {
      return cached.future;
    }
    if (cached != null) _profileAvatarResolutionCache.remove(cacheKey);

    final future = () async {
      try {
        return await supabase.storage
            .from(bucket)
            .createSignedUrl(objectPath, 3600)
            .timeout(const Duration(seconds: 6));
      } catch (error) {
        debugPrint('Private profile avatar signing failed: $error');
        return '';
      }
    }();
    final entry = _ProfileAvatarResolutionEntry(
      future,
      now.add(const Duration(seconds: 45)),
    );
    _profileAvatarResolutionCache[cacheKey] = entry;
    while (_profileAvatarResolutionCache.length > 256) {
      _profileAvatarResolutionCache.remove(
        _profileAvatarResolutionCache.keys.first,
      );
    }
    unawaited(future.then<void>((resolved) {
      if (!identical(_profileAvatarResolutionCache[cacheKey], entry)) return;
      // Successful signed URLs last one hour; denied/missing objects are
      // cached briefly so a privacy denial does not become repeated traffic.
      entry.expiresAt = DateTime.now().add(
        resolved.isEmpty
            ? const Duration(seconds: 45)
            : const Duration(minutes: 50),
      );
    }));
    return future;
  }

  Future<void> loadProfile() async {
    final loadGeneration = ++_profileLoadGeneration;
    var user = supabase.auth.currentUser;
    // On some cold starts the auth SDK restores the token just after this page
    // is constructed. Ask Supabase to restore/validate it once instead of
    // immediately rendering an empty profile.
    if (user == null) {
      try {
        user = (await supabase.auth.getUser().timeout(const Duration(seconds: 5))).user;
      } catch (authError) {
        debugPrint('Profile auth restore failed: $authError');
      }
    }
    if (user == null) {
      if (mounted) {
        setState(() => loading = false);
        showMsg(context, 'حساب واردشده پیدا نشد؛ یک‌بار از حساب خارج و دوباره وارد شوید.');
      }
      return;
    }
    if (!mounted || loadGeneration != _profileLoadGeneration ||
        supabase.auth.currentUser?.id != user.id) return;
    final cacheKey = 'arad_profile_cache_${user.id}';
    // Paint only this account's cache; never reuse the previous session's profile.
    try {
      final prefs = await SharedPreferences.getInstance().timeout(const Duration(seconds: 2));
      final cached = prefs.getString(cacheKey);
      if (cached != null && cached.isNotEmpty) {
        final decoded = jsonDecode(cached);
        if (decoded is Map) {
          profile = Map<String, dynamic>.from(decoded);
          name.text = '${profile['display_name'] ?? profile['full_name'] ?? user.userMetadata?['full_name'] ?? ''}';
          username.text = '${profile['username'] ?? ''}';
          bio.text = '${profile['bio'] ?? ''}';
          profileStatus.text = '${profile['profile_status'] ?? ''}';
          statusEmoji.text = '${profile['status_emoji'] ?? ''}';
          nameEmoji.text = '${profile['name_emoji'] ?? ''}';
          final cachedUrl = '${profile['avatar_url'] ?? ''}'.trim();
          if (cachedUrl.startsWith('emoji:')) {
            avatarImage = null;
          } else if (cachedUrl.isNotEmpty &&
              (cachedUrl.startsWith('https://') || cachedUrl.startsWith('http://')) &&
              !cachedUrl.contains('/profile-avatars/')) {
            avatarImage = CachedNetworkImageProvider(cachedUrl);
          }
          if (mounted) setState(() => loading = false);
          if (cachedUrl.isNotEmpty && !cachedUrl.startsWith('emoji:') &&
              (cachedUrl.contains('/profile-avatars/') ||
               !(cachedUrl.startsWith('https://') || cachedUrl.startsWith('http://')))) {
            unawaited(() async {
              final resolved = await _resolveProfileAvatarUrl(cachedUrl, user!.id);
              if (!mounted || '${profile['avatar_url'] ?? ''}'.trim() != cachedUrl) return;
              setState(() => avatarImage = resolved.isEmpty ? null : CachedNetworkImageProvider(resolved));
            }());
          }
        }
      }
    } catch (_) {}
    // Build a usable local profile from the persisted auth session immediately.
    // The remote profile refresh below only enriches this snapshot.
    if (profile.isEmpty) {
      final metadata = user.userMetadata ?? <String, dynamic>{};
      profile = <String, dynamic>{
        'id': user.id,
        'display_name': (metadata['full_name'] ?? metadata['name'] ?? user.email?.split('@').first ?? 'کاربر').toString(),
        'username': (metadata['preferred_username'] ?? '').toString(),
        'bio': '',
        'avatar_url': (metadata['avatar_url'] ?? metadata['picture'] ?? '').toString(),
      };
      name.text = '${profile['display_name'] ?? ''}';
      username.text = '${profile['username'] ?? ''}';
      bio.text = '';
      if (mounted) setState(() => loading = false);
    }
    try {
      if (!mounted || loadGeneration != _profileLoadGeneration ||
          supabase.auth.currentUser?.id != user.id) return;
      Map<String, dynamic>? row;
      // Keep the profile screen compatible with databases where newer optional
      // columns have not been migrated yet. A missing joined_at/is_verified
      // column must not blank the entire account page.
      try {
        row = await supabase.from('profiles')
            .select('id,username,display_name,full_name,avatar_url,bio,is_online,last_seen,is_verified,created_at,joined_at,profile_status,status_emoji,name_emoji')
            .eq('id', user.id).maybeSingle()
            .timeout(const Duration(seconds: 6));
      } catch (schemaError) {
        debugPrint('Profile optional columns unavailable; retrying minimal profile query: $schemaError');
        row = await supabase.from('profiles')
            .select('id,username,display_name,avatar_url,bio')
            .eq('id', user.id).maybeSingle()
            .timeout(const Duration(seconds: 6));
      }
      final metadata = user.userMetadata ?? <String, dynamic>{};
      final metadataName = (metadata['full_name'] ?? metadata['name'] ?? user.email?.split('@').first ?? '').toString();
      final metadataAvatar = (metadata['avatar_url'] ?? metadata['picture'] ?? '').toString();
      if (row == null) {
        // A verified account can exist before its profile row is created.
        // Create a minimal row where permitted, but keep the page usable if
        // database policy/schema prevents that insert.
        try {
          await supabase.from('profiles').upsert({
            'id': user.id,
            'display_name': metadataName,
          }).timeout(const Duration(seconds: 4));
        } catch (createError) {
          debugPrint('Could not bootstrap missing profile row: $createError');
        }
        row = <String, dynamic>{
          'id': user.id,
          'display_name': metadataName,
          'avatar_url': metadataAvatar,
          'username': '',
          'bio': '',
        };
      }
      if (!mounted || loadGeneration != _profileLoadGeneration ||
          supabase.auth.currentUser?.id != user.id) return;
      final fresh = Map<String, dynamic>.from(row);
      if ((fresh['display_name'] ?? '').toString().trim().isEmpty && metadataName.trim().isNotEmpty) {
        fresh['display_name'] = metadataName;
      }
      if ((fresh['avatar_url'] ?? '').toString().trim().isEmpty && metadataAvatar.trim().isNotEmpty) {
        fresh['avatar_url'] = metadataAvatar;
      }
      profile = fresh;
      name.text = '${profile['display_name'] ?? profile['full_name'] ?? metadataName}';
      username.text = '${profile['username'] ?? ''}';
      bio.text = '${profile['bio'] ?? ''}';
      // Keep every editor field in sync with the fresh server profile. Without
      // this, opening the editor after a network refresh could save blank status
      // values over the user's existing settings.
      profileStatus.text = '${profile['profile_status'] ?? ''}';
      statusEmoji.text = '${profile['status_emoji'] ?? ''}';
      nameEmoji.text = '${profile['name_emoji'] ?? ''}';
      final url = '${profile['avatar_url'] ?? ''}'.trim();
      if (url.startsWith('emoji:') || url.isEmpty) {
        avatarImage = null;
      } else if ((url.startsWith('https://') || url.startsWith('http://')) &&
          !url.contains('/profile-avatars/')) {
        avatarImage = CachedNetworkImageProvider(url);
      } else {
        // Private profile-avatars objects must be rendered through a signed URL,
        // never through their public-object URL (the bucket is intentionally private).
        if (mounted) setState(() => loading = false);
        unawaited(() async {
          final resolved = await _resolveProfileAvatarUrl(url, user!.id);
          if (!mounted || '${profile['avatar_url'] ?? ''}'.trim() != url) return;
          setState(() => avatarImage = resolved.isEmpty ? null : CachedNetworkImageProvider(resolved));
        }());
      }
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(cacheKey, jsonEncode(profile));
      } catch (_) {}
    } catch (e) {
      // A profile/network/schema failure must not leave the account screen blank.
      // Keep the cached row when available; otherwise construct a usable local
      // profile from the authenticated user's metadata and email.
      debugPrint('Profile refresh failed; keeping a local fallback: $e');
      final metadata = user.userMetadata ?? <String, dynamic>{};
      final metadataName = (metadata['full_name'] ?? metadata['name'] ??
          user.email?.split('@').first ?? 'کاربر').toString();
      final metadataAvatar = (metadata['avatar_url'] ?? metadata['picture'] ?? '').toString();
      if (profile.isEmpty) {
        profile = <String, dynamic>{
          'id': user.id,
          'display_name': metadataName,
          'username': '',
          'bio': '',
          'avatar_url': metadataAvatar,
        };
      } else {
        if ('${profile['display_name'] ?? ''}'.trim().isEmpty) {
          profile['display_name'] = metadataName;
        }
        if ('${profile['avatar_url'] ?? ''}'.trim().isEmpty && metadataAvatar.isNotEmpty) {
          profile['avatar_url'] = metadataAvatar;
        }
      }
      name.text = '${profile['display_name'] ?? profile['full_name'] ?? metadataName}';
      username.text = '${profile['username'] ?? ''}';
      bio.text = '${profile['bio'] ?? ''}';
      profileStatus.text = '${profile['profile_status'] ?? ''}';
      statusEmoji.text = '${profile['status_emoji'] ?? ''}';
      nameEmoji.text = '${profile['name_emoji'] ?? ''}';
      final fallbackAvatar = '${profile['avatar_url'] ?? ''}'.trim();
      if (fallbackAvatar.startsWith('emoji:')) {
        avatarImage = null;
      } else {
        try {
          final resolved = await _resolveProfileAvatarUrl(fallbackAvatar, user.id);
          avatarImage = resolved.isEmpty ? null : CachedNetworkImageProvider(resolved);
        } catch (_) {
          avatarImage = null;
        }
      }
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(cacheKey, jsonEncode(profile));
      } catch (_) {}
      if (mounted && loading) {
        showMsg(context, 'نمایش پروفایل محلی؛ برای به‌روزرسانی اطلاعات اینترنت را بررسی کنید.');
      }
    } finally {
      if (mounted && loadGeneration == _profileLoadGeneration) {
        setState(() => loading = false);
      }
    }
  }

  Future<void> saveProfile([BuildContext? editorContext]) async {
    final user = supabase.auth.currentUser;
    if (user == null) {
      if (mounted) showMsg(context, 'برای ویرایش پروفایل ابتدا وارد حساب شوید.');
      return;
    }
    if ((profile['id'] ?? '').toString() != user.id) {
      showMsg(context, 'اطلاعات این حساب هنوز بارگذاری نشده؛ دوباره تلاش کنید.');
      return;
    }
    final display = name.text.trim();
    final cleanUsername = ProfileValidation.normalizeUsername(username.text);
    final currentUsername = (profile['username'] ?? '').toString().trim().toLowerCase();
    final validationError = ProfileValidation.validate(
      displayName: display,
      username: cleanUsername,
      currentUsername: currentUsername,
      bio: bio.text.trim(),
      profileStatus: profileStatus.text.trim(),
      statusEmoji: statusEmoji.text.trim(),
      nameEmoji: nameEmoji.text.trim(),
    );
    if (validationError != null) {
      showMsg(context, validationError);
      return;
    }
    if (cleanUsername.isNotEmpty && cleanUsername != currentUsername) {
      try {
        final duplicate = await supabase.from('profiles')
            .select('id')
            .eq('username', cleanUsername)
            .neq('id', user.id)
            .maybeSingle()
            .timeout(const Duration(seconds: 8));
        if (duplicate != null) {
          showMsg(context, 'این آیدی قبلاً انتخاب شده است؛ یک آیدی دیگر وارد کنید.');
          return;
        }
      } catch (error) {
        debugPrint('Username availability check failed: $error');
        showMsg(context, 'بررسی آزادبودن آیدی انجام نشد؛ دوباره تلاش کنید.');
        return;
      }
    }
    if (supabase.auth.currentUser?.id != user.id) {
      showMsg(context, 'حساب کاربری تغییر کرده است؛ دوباره صفحه را باز کنید.');
      return;
    }
    setState(() => saving = true);
    try {
      final data = <String, dynamic>{
        // display_name is the canonical editable name. The database trigger
        // synchronizes full_name; sending both aliases can revive stale values
        // from older clients and make profile edits appear to revert.
        'display_name': display,
        'username': cleanUsername,
        'bio': bio.text.trim(),
        'profile_status': profileStatus.text.trim(),
        'status_emoji': statusEmoji.text.trim(),
        'name_emoji': nameEmoji.text.trim(),
      };
      const selectedProfileFields =
          'id,display_name,full_name,username,bio,avatar_url,profile_status,status_emoji,name_emoji';
      // Update only profile fields. Presence timestamps are maintained by the
      // presence flow and must not be coupled to a name/bio edit.
      var saved = await supabase.from('profiles')
          .update(data)
          .eq('id', user.id)
          .select(selectedProfileFields)
          .maybeSingle()
          .timeout(const Duration(seconds: 12));
      if (saved == null) {
        // A legacy account may not have a profiles row yet. The INSERT trigger
        // fills full_name from display_name and the row is verified below.
        saved = await supabase.from('profiles')
            .insert({'id': user.id, ...data})
            .select(selectedProfileFields)
            .single()
            .timeout(const Duration(seconds: 12));
      }
      if (supabase.auth.currentUser?.id != user.id) {
        throw StateError('حساب کاربری هنگام ذخیره تغییر کرد؛ اطلاعات حساب جدید دست‌نخورده ماند.');
      }
      final savedRow = Map<String, dynamic>.from(saved);
      if (savedRow['id']?.toString() != user.id ||
          (savedRow['display_name'] ?? '').toString().trim() != display ||
          (savedRow['bio'] ?? '').toString() != bio.text.trim()) {
        throw StateError('سرور نام یا بیو را با مقدار جدید تأیید نکرد؛ تغییرات ذخیره نشد.');
      }
      // Apply the server-confirmed row immediately to this screen. Other
      // screens/devices receive the same row through profiles Realtime.
      _applyRealtimeProfileUpdate(savedRow);
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('arad_profile_cache_${user.id}', jsonEncode(profile));
      } catch (cacheError) {
        debugPrint('Profile cache refresh failed: $cacheError');
      }
      if (mounted) {
        Navigator.of(editorContext ?? context).pop();
        showMsg(context, 'پروفایل ذخیره شد.');
        setState(() {});
      }
    } on PostgrestException catch (e) {
      debugPrint('Profile save failed [${e.code}]: ${e.message} ${e.details}');
      if (mounted) {
        final message = e.message.toLowerCase();
        if (message.contains('username') && (message.contains('duplicate') || message.contains('unique'))) {
          showMsg(context, 'این آیدی قبلاً انتخاب شده است؛ یک آیدی دیگر امتحان کنید.');
        } else {
          showMsg(context, 'ذخیره پروفایل ناموفق بود: ${e.message}');
        }
      }
    } catch (e) {
      debugPrint('Profile save failed: $e');
      if (mounted) showMsg(context, 'ذخیره پروفایل ناموفق بود: ${e.toString()}');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> showAvatarPreview() async {
    if (avatarImage == null) {
      await changeAvatar();
      return;
    }
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: .94),
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: Colors.transparent,
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              onTap: () => Navigator.pop(ctx),
              child: Center(
                child: InteractiveViewer(
                  minScale: 0.8,
                  maxScale: 4,
                  child: Image(image: avatarImage!, fit: BoxFit.contain),
                ),
              ),
            ),
            Positioned(
              top: MediaQuery.of(ctx).padding.top + 8,
              right: 12,
              child: IconButton.filledTonal(
                tooltip: 'بستن عکس',
                onPressed: () => Navigator.pop(ctx),
                icon: const Icon(Icons.close_rounded),
              ),
            ),
            Positioned(
              bottom: MediaQuery.of(ctx).padding.bottom + 18,
              left: 16,
              right: 16,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: FilledButton.tonalIcon(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await changeAvatar();
                      },
                      icon: const Icon(Icons.edit_rounded),
                      label: const Text('تغییر عکس'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await removeAvatar();
                      },
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: const Text('حذف عکس'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // عکس را با حفظ نسبت ابعاد به ۵۱۲ پیکسل و حداکثر ۲۰۰ کیلوبایت فشرده می‌کند.
  Uint8List _prepareAvatarBytes(Uint8List source) {
    final decoded = img.decodeImage(source);
    if (decoded == null) throw StateError('فرمت تصویر قابل خواندن نیست.');
    final oriented = img.bakeOrientation(decoded);
    final resized = img.copyResize(
      oriented,
      width: oriented.width >= oriented.height ? 512 : null,
      height: oriented.height > oriented.width ? 512 : null,
      interpolation: img.Interpolation.average,
    );
    for (var quality = 88; quality >= 32; quality -= 8) {
      final encoded = Uint8List.fromList(img.encodeJpg(resized, quality: quality));
      if (encoded.lengthInBytes <= 200 * 1024) return encoded;
    }
    throw StateError('حجم عکس پس از فشرده‌سازی هنوز بیشتر از ۲۰۰ کیلوبایت است.');
  }

  Future<void> changeAvatar() async {
    String? uploadedPath;
    String? uploadedOwnerId;
    try {
      final x = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 88,
        maxWidth: 900,
        maxHeight: 900,
      );
      if (x == null) return;
      final originalBytes = await x.readAsBytes();
      final bytes = _prepareAvatarBytes(originalBytes);
      final user = supabase.auth.currentUser;
      if (user == null) throw StateError('برای تغییر عکس ابتدا وارد حساب شوید.');
      final uid = user.id;
      uploadedOwnerId = uid;
      // A unique object key prevents stale CDN/image-provider cache hits.
      final path = '$uid/avatar_${DateTime.now().microsecondsSinceEpoch}.jpg';
      uploadedPath = path;
      await supabase.storage.from('profile-avatars').uploadBinary(
        path,
        bytes,
        fileOptions: const FileOptions(upsert: false, contentType: 'image/jpeg'),
      );
      final privateAvatarPath = 'profile-avatars/$path';
      final savedAvatar = await supabase.from('profiles')
          .update({'avatar_url': privateAvatarPath})
          .eq('id', uid)
          .select('id,avatar_url')
          .maybeSingle();
      if (supabase.auth.currentUser?.id != uid) {
        throw StateError('حساب هنگام ذخیره عکس تغییر کرد؛ دوباره تلاش کنید.');
      }
      if (savedAvatar == null ||
          savedAvatar['id']?.toString() != uid ||
          (savedAvatar['avatar_url'] ?? '').toString() != privateAvatarPath) {
        throw StateError('سرور ذخیره عکس پروفایل را تأیید نکرد.');
      }
      // Paint the selected image immediately on this device. Other devices
      // receive the same versioned Storage path through profiles Realtime.
      profile = <String, dynamic>{...profile, ...Map<String, dynamic>.from(savedAvatar)};
      if (mounted) setState(() => avatarImage = MemoryImage(bytes));
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('arad_profile_cache_$uid', jsonEncode(profile));
      } catch (cacheError) {
        debugPrint('Profile avatar cache refresh failed: $cacheError');
      }
      if (mounted) showMsg(context, 'عکس پروفایل ذخیره شد و برای نمایش در حساب‌ها به‌روزرسانی شد.');
    } catch (e) {
      // If the database update fails after upload, remove the unreferenced
      // object instead of leaving an invisible avatar behind.
      final path = uploadedPath;
      final uid = uploadedOwnerId;
      if (path != null && uid != null && path.startsWith('$uid/')) {
        try {
          await supabase.storage.from('profile-avatars').remove([path]);
        } catch (cleanupError) {
          debugPrint('Failed profile avatar upload cleanup: $cleanupError');
        }
      }
      if (mounted) showMsg(context, 'تغییر عکس ناموفق بود: $e');
    }
  }

  Future<void> removeAvatar() async {
    final user = supabase.auth.currentUser;
    if (user == null) return;
    try {
      final saved = await supabase.from('profiles')
          .update({'avatar_url': null})
          .eq('id', user.id)
          .select('id,avatar_url')
          .single();
      final savedRow = Map<String, dynamic>.from(saved);
      if (savedRow['id']?.toString() != user.id || savedRow['avatar_url'] != null) {
        throw StateError('حذف عکس از پروفایل تأیید نشد.');
      }
      final oldAvatar = '${profile['avatar_url'] ?? ''}'.trim();
      _applyRealtimeProfileUpdate(savedRow);
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('arad_profile_cache_${user.id}', jsonEncode(profile));
      } catch (_) {}
      // Remove only the previous object owned by this account.
      try {
        final uri = Uri.tryParse(oldAvatar);
        final segments = uri?.pathSegments ?? const <String>[];
        final bucketIndex = segments.indexOf('profile-avatars');
        final oldPath = bucketIndex >= 0 && bucketIndex + 1 < segments.length
            ? segments.skip(bucketIndex + 1).join('/')
            : oldAvatar.startsWith('profile-avatars/')
                ? oldAvatar.substring('profile-avatars/'.length)
                : '';
        if (oldPath.startsWith('${user.id}/')) {
          await supabase.storage.from('profile-avatars').remove([oldPath]);
        }
      } catch (cleanupError) {
        debugPrint('Old profile avatar cleanup skipped: $cleanupError');
      }
      if (mounted) showMsg(context, 'عکس پروفایل حذف شد.');
    } catch (e) {
      if (mounted) showMsg(context, 'حذف عکس ناموفق بود: $e');
    }
  }

  Future<void> showProfileQr() async {
    final un='${profile['username'] ?? ''}'.trim();
    if(un.isEmpty){showMsg(context,'ابتدا یک آیدی برای پروفایل تنظیم کنید.');return;}
    final userId = supabase.auth.currentUser?.id ?? '';
    if (userId.isEmpty || userId != (profile['id'] ?? '').toString()) {
      showMsg(context, 'شناسه حساب برای ساخت QR معتبر نیست؛ دوباره پروفایل را بارگذاری کنید.');
      return;
    }
    // Use the deployed public profile landing function shared by the invite
    // page. The old arad-messenger.app domain was not configured in this app.
    final link = 'https://bkbdcqequyvubjmrbpqo.supabase.co/functions/v1/user-profile-invite?user_id=' +
        Uri.encodeComponent(userId);
    await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('QR پروفایل'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(18)),child:QrImageView(data:link,size:220,version:QrVersions.auto)),
        const SizedBox(height:12),Text('@$un',style:const TextStyle(fontWeight:FontWeight.w900)),
        const SizedBox(height:6),Text(link,textAlign:TextAlign.center,style:TextStyle(color:Theme.of(ctx).colorScheme.onSurfaceVariant,fontSize:12)),
      ]),
      actions:[TextButton(onPressed:()=>Clipboard.setData(ClipboardData(text:link)),child:const Text('کپی لینک')),FilledButton.icon(onPressed:()=>Share.share(link),icon:const Icon(Icons.share_rounded),label:const Text('اشتراک‌گذاری'))],
    ));
  }

  Future<void> requestVerification() async {
    final uid = supabase.auth.currentUser?.id;
    if (uid == null) return;
    try {
      final p = await supabase.from('profiles').select('joined_at,is_verified').eq('id', uid).maybeSingle();
      final joined = DateTime.tryParse(p?['joined_at']?.toString() ?? '');
      if (joined == null || DateTime.now().toUtc().isBefore(joined.toUtc().add(const Duration(days: 60)))) {
        showMsg(context, 'برای درخواست تیک آبی باید حداقل دو ماه از عضویت این حساب گذشته باشد.');
        return;
      }
      if (p?['is_verified'] == true) {
        showMsg(context, 'این حساب قبلاً تیک آبی دارد.');
        return;
      }
      final existing = await supabase.from('verification_requests').select('status').eq('user_id', uid).maybeSingle();
      if (existing != null) {
        showMsg(context, existing['status'] == 'pending' ? 'درخواست شما در حال بررسی است.' : 'برای این حساب قبلاً درخواست ثبت شده است.');
        return;
      }
      await supabase.from('verification_requests').insert({'user_id': uid});
      if (mounted) showMsg(context, 'درخواست تیک آبی ارسال شد.');
    } catch (e) {
      if (mounted) showMsg(context, 'ارسال درخواست ناموفق بود: $e');
    }
  }

  Future<void> switchAccount() async {
    if (!mounted) return;
    final emails = await rememberedAccountEmails();
    if (!mounted) return;
    if (emails.length <= 1) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => const AccountSwitcherPage()));
      if (mounted) await loadProfile();
      return;
    }
    final active = supabase.auth.currentUser?.email?.trim().toLowerCase();
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Text('تغییر حساب', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
            ),
            ...emails.map((mail) {
              final isActive = mail.toLowerCase() == active;
              return Card(
                child: ListTile(
                  leading: CircleAvatar(child: Text(mail.isEmpty ? '?' : mail[0].toUpperCase())),
                  title: Text(mail, overflow: TextOverflow.ellipsis),
                  subtitle: Text(isActive ? 'حساب فعال' : 'برای ورود به این حساب بزنید'),
                  trailing: Icon(isActive ? Icons.check_circle_rounded : Icons.touch_app_rounded),
                  onTap: isActive ? () => Navigator.pop(sheet) : () async {
                    final token = await _profileSecureAccounts.read(key: 'account_refresh_${mail.toLowerCase()}');
                    if (token == null || token.isEmpty) {
                      if (sheet.mounted) showMsg(sheet, 'نشست ذخیره‌شده این حساب پیدا نشد.');
                      return;
                    }
                    try {
                      final res = await supabase.auth.setSession(token);
                      if (res.session == null) throw const AuthException('نشست حساب منقضی شده است.');
                      await rememberCurrentSession();
                      await appTheme.loadForUser();
                      if (sheet.mounted) Navigator.pop(sheet);
                    } catch (e) {
                      if (sheet.mounted) showMsg(sheet, 'تغییر حساب ناموفق بود: $e');
                    }
                  },
                ),
              );
            }),
          ],
        ),
      ),
    );
    if (mounted) await loadProfile();
  }

  Future<void> logoutThisAccount() async {
    final email = supabase.auth.currentUser?.email?.trim().toLowerCase();
    if (email != null && email.isNotEmpty) await _profileSecureAccounts.delete(key: 'account_refresh_$email');
    await supabase.auth.signOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => LoginPage()), (_) => false);
  }

  Widget glass(Widget child) {
    final s = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          decoration: BoxDecoration(
            color: s.surface.withValues(alpha: dark ? .72 : .82),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: s.onSurface.withValues(alpha: .09)),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .08), blurRadius: 20, offset: const Offset(0, 7))],
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _profileFieldLabel(BuildContext context, String label, IconData icon) {
    final scheme = Theme.of(context).colorScheme;
    return Row(children: [
      Icon(icon, size: 17, color: scheme.primary),
      const SizedBox(width: 7),
      Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: scheme.onSurface)),
    ]);
  }

  Future<void> editProfile() async {
    name.text = '${profile['display_name'] ?? profile['full_name'] ?? ''}';
    username.text = '${profile['username'] ?? ''}';
    bio.text = '${profile['bio'] ?? ''}';
    profileStatus.text = '${profile['profile_status'] ?? ''}';
    statusEmoji.text = '${profile['status_emoji'] ?? ''}';
    nameEmoji.text = '${profile['name_emoji'] ?? ''}';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheet) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
            child: Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(sheet).height * .92,
              ),
              color: Theme.of(sheet).colorScheme.surface.withValues(alpha: .92),
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
              child: SafeArea(
                top: false,
                child: ListView(
                  shrinkWrap: false,
                  children: [
                    Center(child: Container(width: 42, height: 4, decoration: BoxDecoration(color: Theme.of(sheet).colorScheme.onSurface.withValues(alpha: .22), borderRadius: BorderRadius.circular(4)))),
                    const SizedBox(height: 18),
                    const Text('ویرایش پروفایل', textAlign: TextAlign.center, style: TextStyle(fontSize: 23, fontWeight: FontWeight.w900, letterSpacing: -.3)),
                    const SizedBox(height: 5),
                    Text('اطلاعاتت را مرتب و به‌روز نگه دار', textAlign: TextAlign.center, style: TextStyle(color: Theme.of(sheet).colorScheme.onSurfaceVariant, fontSize: 13)),
                    const SizedBox(height: 18),
                    Center(
                      child: Column(
                        children: [
                          InkWell(
                            customBorder: const CircleBorder(),
                            onTap: saving ? null : changeAvatar,
                            child: Stack(
                              alignment: Alignment.bottomRight,
                              children: [
                                Hero(
                                  tag: 'profile-avatar-${profile['id'] ?? 'unknown'}',
                                  child: avatar(profile, size: 82),
                                ),
                                Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: Theme.of(sheet).colorScheme.primary,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: Theme.of(sheet).colorScheme.surface, width: 2),
                                  ),
                                  child: const Icon(Icons.camera_alt_rounded, size: 16, color: Colors.white),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextButton.icon(
                            onPressed: saving ? null : changeAvatar,
                            icon: const Icon(Icons.photo_library_outlined, size: 17),
                            label: const Text('تغییر عکس نمایه'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topRight,
                          end: Alignment.bottomLeft,
                          colors: [
                            Theme.of(sheet).colorScheme.primary.withValues(alpha: .16),
                            Theme.of(sheet).colorScheme.tertiary.withValues(alpha: .10),
                            Theme.of(sheet).colorScheme.surfaceContainerHighest.withValues(alpha: .45),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: Theme.of(sheet).colorScheme.primary.withValues(alpha: .20)),
                      ),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Row(children: [
                          Icon(Icons.auto_awesome_rounded, size: 17, color: Theme.of(sheet).colorScheme.primary),
                          const SizedBox(width: 7),
                          Text('پیش‌نمایش نام و معرفی', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: Theme.of(sheet).colorScheme.primary)),
                          const Spacer(),
                          const Icon(Icons.visibility_outlined, size: 17),
                        ]),
                        const SizedBox(height: 12),
                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: name,
                          builder: (context, nameValue, _) => ValueListenableBuilder<TextEditingValue>(
                            valueListenable: nameEmoji,
                            builder: (context, emojiValue, _) {
                              final shownName = nameValue.text.trim().isEmpty ? 'نام شما' : nameValue.text.trim();
                              return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                                Flexible(child: Text(shownName, maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900))),
                                if (emojiValue.text.trim().isNotEmpty) ...[
                                  const SizedBox(width: 6),
                                  Text(emojiValue.text.trim(), style: const TextStyle(fontSize: 19)),
                                ],
                              ]);
                            },
                          ),
                        ),
                        const SizedBox(height: 5),
                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: bio,
                          builder: (context, value, _) => Text(
                            value.text.trim().isEmpty ? 'معرفی کوتاه شما اینجا نمایش داده می‌شود' : value.text.trim(),
                            textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, height: 1.5, color: Theme.of(sheet).colorScheme.onSurfaceVariant),
                          ),
                        ),
                      ]),
                    ),
                    const SizedBox(height: 18),
                    _profileFieldLabel(sheet, 'نام نمایشی', Icons.badge_outlined),
                    const SizedBox(height: 7),
                    TextField(controller: name, textDirection: TextDirection.rtl, textInputAction: TextInputAction.next, maxLength: 40, decoration: const InputDecoration(hintText: 'نامی که دیگران می‌بینند', counterText: '', prefixIcon: Icon(Icons.person_outline_rounded))),
                    const SizedBox(height: 10),
                    _profileFieldLabel(sheet, 'ایموجی کنار نام', Icons.emoji_emotions_outlined),
                    const SizedBox(height: 7),
                    TextField(controller: nameEmoji, textDirection: TextDirection.ltr, maxLength: 8, decoration: const InputDecoration(hintText: 'مثلاً ✨', counterText: '', prefixIcon: Icon(Icons.emoji_emotions_outlined))),
                    const SizedBox(height: 12),
                    _profileFieldLabel(sheet, 'وضعیت کوتاه', Icons.bubble_chart_outlined),
                    const SizedBox(height: 7),
                    Row(children: [
                      SizedBox(width: 76, child: TextField(controller: statusEmoji, textAlign: TextAlign.center, textDirection: TextDirection.ltr, maxLength: 8, decoration: const InputDecoration(hintText: '🙂', counterText: ''))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: profileStatus, textDirection: TextDirection.rtl, maxLength: 70, decoration: const InputDecoration(hintText: 'مثلاً در حال کار یا پاسخ‌گو نیستم', counterText: ''))),
                    ]),
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, children: ['😊','🔥','💚','🎉','🌙','✨','🎧','⚡'].map((emoji) => ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(emoji, style: const TextStyle(fontSize: 17)),
                      onPressed: () => statusEmoji.text = emoji,
                    )).toList()),
                    const SizedBox(height: 14),
                    _profileFieldLabel(sheet, 'شناسه کاربری', Icons.alternate_email_rounded),
                    const SizedBox(height: 7),
                    TextField(controller: username, textDirection: TextDirection.ltr, textInputAction: TextInputAction.next, maxLength: 32, decoration: const InputDecoration(hintText: 'your_username', counterText: '', prefixText: '@', prefixIcon: Icon(Icons.alternate_email_rounded))),
                    const SizedBox(height: 4),
                    Text('فقط حروف انگلیسی، عدد و زیرخط؛ حداقل ۵ کاراکتر', textDirection: TextDirection.rtl, style: TextStyle(color: Theme.of(sheet).colorScheme.onSurfaceVariant, fontSize: 11.5)),
                    const SizedBox(height: 14),
                    _profileFieldLabel(sheet, 'بیوگرافی', Icons.notes_rounded),
                    const SizedBox(height: 7),
                    TextField(controller: bio, textDirection: TextDirection.rtl, textAlignVertical: TextAlignVertical.top, maxLines: 4, minLines: 3, maxLength: 150, decoration: const InputDecoration(hintText: 'چند کلمه درباره خودت بنویس…', alignLabelWithHint: true, prefixIcon: Icon(Icons.info_outline_rounded))),
                    const SizedBox(height: 8),
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: bio,
                      builder: (context, value, _) {
                        final text = value.text.trim();
                        final scheme = Theme.of(sheet).colorScheme;
                        return Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest.withValues(alpha: .55),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: scheme.outlineVariant.withValues(alpha: .6)),
                          ),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Icon(Icons.visibility_outlined, size: 16, color: scheme.primary),
                              const SizedBox(width: 6),
                              Text('پیش‌نمایش بیو', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: scheme.primary)),
                              const Spacer(),
                              Text('${value.text.length}/150', style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                            ]),
                            const SizedBox(height: 7),
                            Text(
                              text.isEmpty ? 'بیوی شما اینجا نمایش داده می‌شود…' : text,
                              textDirection: TextDirection.rtl,
                              style: TextStyle(height: 1.55, color: text.isEmpty ? scheme.onSurfaceVariant : scheme.onSurface),
                            ),
                          ]),
                        );
                      },
                    ),
                    const SizedBox(height: 7),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: Theme.of(sheet).colorScheme.primaryContainer.withValues(alpha: .42), borderRadius: BorderRadius.circular(14)),
                      child: Row(children: [
                        Icon(Icons.tips_and_updates_outlined, color: Theme.of(sheet).colorScheme.primary, size: 19),
                        const SizedBox(width: 9),
                        Expanded(child: Text('نام واضح، آیدی کوتاه و بیوی مختصر، پیدا کردن حسابت را آسان‌تر می‌کند.', style: TextStyle(fontSize: 12, height: 1.45, color: Theme.of(sheet).colorScheme.onSurfaceVariant))),
                      ]),
                    ),
                    const SizedBox(height: 18),
                    SizedBox(width: double.infinity, child: FilledButton.icon(
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                      onPressed: saving ? null : () => saveProfile(sheet),
                      icon: saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.check_rounded),
                      label: Text(saving ? 'در حال ذخیره…' : 'ذخیره تغییرات', style: const TextStyle(fontWeight: FontWeight.w800)),
                    )),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const AppSkeletonList(count: 5);
    final s = Theme.of(context).colorScheme;
    final display = [
      profile['display_name'],
      profile['full_name'],
      profile['username'],
    ].map((value) => (value ?? '').toString().trim())
      .firstWhere((value) => value.isNotEmpty, orElse: () => 'کاربر');
    final displayInitial = display.trim().runes.isEmpty ? 'ک' : String.fromCharCode(display.trim().runes.first).toUpperCase();
    final avatarIdentity = (profile['id'] ?? profile['username'] ?? display).toString();
    var avatarHash = 0;
    for (final rune in avatarIdentity.runes) { avatarHash = (avatarHash * 31 + rune) & 0x7fffffff; }
    final profileAvatarColor = HSVColor.fromAHSV(1, (avatarHash % 360).toDouble(), .58, .70).toColor();
    final un = '${profile['username'] ?? ''}'.trim();
    final b = '${profile['bio'] ?? ''}'.trim();
    final verified = profile['is_verified'] == true;
    final owner = profile['is_owner'] == true || supabase.auth.currentUser?.email?.toLowerCase() == 'harad896@gmail.com';
    final profileAvatarUrl = '${profile['avatar_url'] ?? ''}'.trim();
    final profileAvatarFallbackUrl = supabase.auth.currentUser?.id == null ? '' : supabase.storage.from('profile-avatars').getPublicUrl('${supabase.auth.currentUser!.id}/avatar.jpg');

    final email = supabase.auth.currentUser?.email?.trim() ?? '';
    final phone = supabase.auth.currentUser?.phone?.trim() ?? '';
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.axis == Axis.vertical) {
          final visible = notification.metrics.pixels <= 8;
          if (visible != _profileTopGlowVisible && mounted) setState(() => _profileTopGlowVisible = visible);
        }
        return false;
      },
      child: ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 110),
      children: [
        AnimatedOpacity(
          opacity: _profileTopGlowVisible ? 1 : 0,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          child: Container(
            height: 8,
            margin: const EdgeInsets.fromLTRB(26, 1, 26, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              gradient: LinearGradient(colors: [
                s.primary.withValues(alpha: .02),
                s.primary.withValues(alpha: .78),
                s.tertiary.withValues(alpha: .58),
                s.primary.withValues(alpha: .02),
              ]),
              boxShadow: [BoxShadow(color: s.primary.withValues(alpha: _profileTopGlowVisible ? .36 : 0), blurRadius: 24, spreadRadius: 2)],
            ),
          ),
        ),
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(
            color: s.surface.withValues(alpha: .52),
            borderRadius: BorderRadius.circular(17),
            border: Border.all(color: s.outline.withValues(alpha: .20)),
          ),
          child: Row(children: [
            Icon(Icons.person_outline_rounded, color: s.primary, size: 21),
            const SizedBox(width: 9),
            const Expanded(child: Text('پروفایل', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900))),
            Container(width: 34, height: 3, decoration: BoxDecoration(color: s.primary.withValues(alpha: .55), borderRadius: BorderRadius.circular(4))),
          ]),
        ),
        const SizedBox(height: 2),
        ProfileLiveBackground(profileId: supabase.auth.currentUser?.id ?? 'local'),
        const SizedBox(height: 12),
        glass(Padding(
          padding: const EdgeInsets.fromLTRB(18, 24, 18, 20),
          child: Column(children: [
            Align(
              alignment: Alignment.centerRight,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(color: s.primaryContainer.withValues(alpha: .72), borderRadius: BorderRadius.circular(30)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.account_circle_outlined, size: 15, color: s.primary),
                  const SizedBox(width: 6),
                  Text('حساب کاربری من', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: s.primary)),
                ]),
              ),
            ),
            const SizedBox(height: 18),
            GestureDetector(
              onTap: showAvatarPreview,
              child: Stack(clipBehavior: Clip.none, children: [
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [s.primary, s.tertiary, s.primary.withValues(alpha: .45)],
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                    ),
                    boxShadow: [BoxShadow(color: s.primary.withValues(alpha: .22), blurRadius: 22, spreadRadius: 1)],
                  ),
                  child: CircleAvatar(
                    radius: 52,
                    backgroundColor: profileAvatarColor,
                    // Render the image as a child so a broken remote URL
                    // cannot leave a blank avatar with no recovery affordance.
                    backgroundImage: null,
                    child: profileAvatarUrl.startsWith('emoji:')
                        ? Text(profileAvatarUrl.substring(6), style: const TextStyle(fontSize: 52))
                        : avatarImage == null
                            ? Text(displayInitial.isEmpty ? '?' : displayInitial,
                                style: const TextStyle(fontSize: 46, fontWeight: FontWeight.w900, color: Colors.white))
                            : ClipOval(
                                child: SizedBox(
                                  width: 104,
                                  height: 104,
                                  child: Image(
                                    image: avatarImage!,
                                    fit: BoxFit.cover,
                                    // Keep a visible loading state while the disk/network
                                    // cache resolves; a slow avatar must never look blank.
                                    loadingBuilder: (context, child, progress) {
                                      if (progress == null) return child;
                                      return Center(
                                        child: SizedBox(
                                          width: 20,
                                          height: 20,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            value: progress.expectedTotalBytes == null
                                                ? null
                                                : progress.cumulativeBytesLoaded /
                                                    progress.expectedTotalBytes!,
                                          ),
                                        ),
                                      );
                                    },
                                    errorBuilder: (context, error, stackTrace) {
                                      if (profileAvatarFallbackUrl.isNotEmpty &&
                                          profileAvatarFallbackUrl != profileAvatarUrl) {
                                        return Image.network(
                                          profileAvatarFallbackUrl,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) => Text(
                                            displayInitial.isEmpty ? '?' : displayInitial,
                                            style: TextStyle(fontSize: 46, fontWeight: FontWeight.w900, color: s.onSurfaceVariant),
                                          ),
                                        );
                                      }
                                      return Text(
                                        displayInitial.isEmpty ? '?' : displayInitial,
                                        style: TextStyle(fontSize: 46, fontWeight: FontWeight.w900, color: s.onSurfaceVariant),
                                      );
                                    },
                                  ),
                                ),
                              ),
                  ),
                ),
                Positioned(
                  right: -3,
                  bottom: -3,
                  child: Material(
                    color: s.primary,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: changeAvatar,
                      child: const Padding(
                        padding: EdgeInsets.all(10),
                        child: Icon(Icons.camera_alt_rounded, size: 18, color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 14),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 7,
              runSpacing: 5,
              children: [
                Text(display, textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w900, letterSpacing: -.35)),
                if ('${profile['name_emoji'] ?? ''}'.trim().isNotEmpty)
                  Text('${profile['name_emoji']}', style: const TextStyle(fontSize: 20)),
                if (verified) Icon(Icons.verified_rounded, color: s.primary, size: 22),
              ],
            ),
            const SizedBox(height: 5),
            Text('نمایه شخصی گپ‌رسان', style: TextStyle(fontSize: 11, letterSpacing: .2, color: s.onSurfaceVariant)),
            if ('${profile['profile_status'] ?? ''}'.trim().isNotEmpty) ...[
              const SizedBox(height: 7),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if ('${profile['status_emoji'] ?? ''}'.trim().isNotEmpty)
                  Text('${profile['status_emoji']}', style: const TextStyle(fontSize: 16)),
                const SizedBox(width: 5),
                Flexible(child: Text('${profile['profile_status']}', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: s.onSurfaceVariant, height: 1.4))),
              ]),
            ],
            if (un.isNotEmpty) ...[
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(color: s.surfaceContainerHighest.withValues(alpha: .65), borderRadius: BorderRadius.circular(30)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  SelectableText('@$un', textDirection: TextDirection.ltr, style: TextStyle(color: s.primary, fontWeight: FontWeight.w800, letterSpacing: .2)),
                  const SizedBox(width: 7),
                  InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () { Clipboard.setData(ClipboardData(text: '@$un')); showMsg(context, 'آیدی کپی شد.'); },
                    child: Padding(padding: const EdgeInsets.all(3), child: Icon(Icons.copy_rounded, size: 15, color: s.onSurfaceVariant)),
                  ),
                ]),
              ),
            ] else ...[
              const SizedBox(height: 6),
              Text('هنوز آیدی تنظیم نشده', style: TextStyle(color: s.onSurfaceVariant, fontSize: 12)),
            ],
            const SizedBox(height: 20),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(17),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                  colors: [
                    s.primaryContainer.withValues(alpha: .58),
                    s.surfaceContainerHighest.withValues(alpha: .58),
                  ],
                ),
                borderRadius: BorderRadius.circular(23),
                border: Border.all(color: s.primary.withValues(alpha: .20)),
                boxShadow: [BoxShadow(color: s.primary.withValues(alpha: .07), blurRadius: 22, offset: const Offset(0, 8))],
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Container(
                    width: 36, height: 36,
                    decoration: BoxDecoration(color: s.primary.withValues(alpha: .13), borderRadius: BorderRadius.circular(12)),
                    child: Icon(Icons.auto_awesome_rounded, size: 19, color: s.primary),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('درباره من', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
                    SizedBox(height: 2),
                    Text('چند خط برای معرفی خودت', style: TextStyle(fontSize: 11)),
                  ])),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'ویرایش بیو',
                    onPressed: editProfile,
                    icon: Icon(Icons.edit_rounded, color: s.primary, size: 19),
                  ),
                ]),
                const SizedBox(height: 13),
                Container(height: 1, color: s.outlineVariant.withValues(alpha: .55)),
                const SizedBox(height: 13),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.format_quote_rounded, size: 25, color: s.primary.withValues(alpha: .75)),
                  const SizedBox(width: 7),
                  Expanded(child: b.isEmpty
                    ? Text('اینجا داستان کوتاه خودت را بنویس؛ علایق، کارها یا چیزی که دوست داری دیگران درباره‌ات بدانند.',
                        textAlign: TextAlign.start,
                        style: TextStyle(color: s.onSurfaceVariant, height: 1.75, fontSize: 13))
                    : SelectableText(
                        b,
                        textAlign: TextAlign.start,
                        style: TextStyle(color: s.onSurface, height: 1.8, fontSize: 14, fontWeight: FontWeight.w500),
                      ),
                  ),
                ]),
                if (b.isEmpty) ...[
                  const SizedBox(height: 12),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton.tonalIcon(
                      onPressed: editProfile,
                      icon: const Icon(Icons.edit_note_rounded, size: 18),
                      label: const Text('نوشتن معرفی من'),
                    ),
                  ),
                ],
              ]),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                onPressed: editProfile,
                icon: const Icon(Icons.edit_rounded),
                label: const Text('ویرایش پروفایل', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
            const SizedBox(height: 9),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: showProfileQr,
                  icon: const Icon(Icons.qr_code_rounded, size: 19),
                  label: const Text('QR پروفایل'),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: switchAccount,
                  icon: const Icon(Icons.swap_horiz_rounded, size: 19),
                  label: const Text('تغییر حساب'),
                ),
              ),
            ]),
          ]),
        )),
        const SizedBox(height: 20),
        Row(children: [
          Icon(Icons.manage_accounts_rounded, color: s.primary, size: 22),
          const SizedBox(width: 8),
          const Text('مدیریت حساب و دسترسی‌ها', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
        ]),
        const SizedBox(height: 10),
        glass(Column(children: [
          if (email.isNotEmpty || phone.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('اطلاعات حساب', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: s.onSurface)),
                const SizedBox(height: 10),
                if (email.isNotEmpty) Row(children: [
                  Icon(Icons.email_outlined, size: 19, color: s.primary),
                  const SizedBox(width: 10),
                  Expanded(child: Text(email, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr)),
                ]),
                if (phone.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Row(children: [
                    Icon(Icons.phone_outlined, size: 19, color: s.primary),
                    const SizedBox(width: 10),
                    Text(phone, textDirection: TextDirection.ltr),
                  ]),
                ],
              ]),
            ),
          if (email.isNotEmpty || phone.isNotEmpty) const Divider(height: 1),
          ListTile(
            leading: CircleAvatar(backgroundColor: s.primaryContainer, child: Icon(Icons.person_add_alt_1_rounded, color: s.primary)),
            title: const Text('حساب‌ها', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: const Text('مدیریت و افزودن حساب‌های دیگر'),
            onTap: switchAccount,
          ),
          const Divider(height: 1),
          ListTile(
            leading: CircleAvatar(backgroundColor: s.primaryContainer, child: Icon(Icons.verified_rounded, color: s.primary)),
            title: const Text('درخواست تیک آبی', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: const Text('پس از حداقل دو ماه فعالیت قابل درخواست است'),
            onTap: requestVerification,
          ),
          if (owner) ...[
            const Divider(height: 1),
            ListTile(
              leading: CircleAvatar(backgroundColor: s.primaryContainer, child: Icon(Icons.admin_panel_settings_rounded, color: s.primary)),
              title: const Text('مدیریت تیک آبی', style: TextStyle(fontWeight: FontWeight.w800)),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const OwnerAdminPage())),
            ),
          ],
          const Divider(height: 1),
          ListTile(
            leading: CircleAvatar(backgroundColor: s.primaryContainer, child: Icon(Icons.people_alt_rounded, color: s.primary)),
            title: const Text('شخصی و مخاطبین', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: const Text('دسترسی به مخاطبین و مدیریت ارتباط‌ها'),
            trailing: const Icon(Icons.chevron_left_rounded),
            onTap: widget.onOpenContacts ?? () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => ContactsToolsPage()),
              );
            },
          ),
          const Divider(height: 1),
          ListTile(
            leading: CircleAvatar(backgroundColor: s.primaryContainer, child: Icon(Icons.settings_rounded, color: s.primary)),
            title: const Text('تنظیمات حساب کاربری', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: const Text('حریم خصوصی، اعلان‌ها، ظاهر و تنظیمات برنامه'),
            trailing: const Icon(Icons.chevron_left_rounded),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ProfessionalSettingsPage())),
          ),
          const Divider(height: 1),
          ListTile(
            leading: CircleAvatar(backgroundColor: s.primaryContainer, child: Icon(Icons.palette_rounded, color: s.primary)),
            title: const Text('شخصی‌سازی چت', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: const Text('پس‌زمینه و ظاهر گفتگوها'),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ChatBackgroundPage())),
          ),
          const Divider(height: 1),
          ListTile(
            leading: SavedMessagesIdentityMark(size: 42),
            title: const Text('پیام‌های ذخیره‌شده', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: const Text('دسترسی سریع به پیام‌های مهم'),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SavedMessagesPage())),
          ),
          const Divider(height: 1),
          ListTile(
            leading: CircleAvatar(backgroundColor: s.errorContainer, child: Icon(Icons.logout_rounded, color: s.error)),
            title: const Text('خروج از حساب', style: TextStyle(fontWeight: FontWeight.w800)),
            onTap: logoutThisAccount,
          ),
        ])),
      ],
      ),
    );
  }
}

class ProfileOptionPage extends StatefulWidget {
  final String title;
  final IconData icon;
  const ProfileOptionPage({super.key, required this.title, required this.icon});
  @override
  State<ProfileOptionPage> createState() => _ProfileOptionPageState();
}

class _ProfileOptionPageState extends State<ProfileOptionPage> {
  bool enabled = true;
  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: Container(
                decoration: BoxDecoration(
                  color: s.surface.withValues(alpha: .72),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: s.onSurface.withValues(alpha: .08)),
                ),
                child: SwitchListTile(
                  secondary: CircleAvatar(
                    backgroundColor: s.primaryContainer,
                    child: Icon(widget.icon, color: s.primary),
                  ),
                  title: Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: const Text('تنظیم این بخش برای همین حساب ذخیره می‌شود.'),
                  value: enabled,
                  onChanged: (v) => setState(() => enabled = v),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class VerificationAdminPage extends StatefulWidget {
  const VerificationAdminPage({super.key});
  @override
  State<VerificationAdminPage> createState() => _VerificationAdminPageState();
}

class _VerificationAdminPageState extends State<VerificationAdminPage> {
  List<Map<String, dynamic>> rows = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final data = await supabase.from('verification_requests').select('id,user_id,status,created_at').order('created_at', ascending: false);
      final list = List<Map<String, dynamic>>.from(data);
      for (final r in list) {
        final p = await supabase.from('profiles').select('display_name,username,avatar_url,is_verified').eq('id', r['user_id']).maybeSingle();
        r['profile'] = p ?? {};
      }
      if (mounted) setState(() { rows = list; loading = false; });
    } catch (e) {
      if (mounted) {
        setState(() => loading = false);
        showMsg(context, 'بارگذاری درخواست‌ها ناموفق بود: $e');
      }
    }
  }

  Future<void> decide(Map<String, dynamic> row, bool approve) async {
    try {
      await supabase.rpc('owner_set_verification', params: {
        'p_user_id': row['user_id'],
        'p_verified': approve,
      });
      await load();
    } catch (e) {
      if (mounted) showMsg(context, 'عملیات ناموفق بود: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    if (loading) return const Scaffold(body: AppSkeletonList(count: 5));
    return Scaffold(
      appBar: AppBar(title: const Text('درخواست‌های تیک آبی')),
      body: rows.isEmpty
          ? const Center(child: Text('درخواستی وجود ندارد.'))
          : ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: rows.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final row = rows[i];
                final p = Map<String, dynamic>.from(row['profile'] ?? {});
                final status = '${row['status'] ?? 'pending'}';
                return Card(
                  child: ListTile(
                    leading: avatar(p),
                    title: Text('${p['display_name'] ?? p['username'] ?? 'کاربر'}', style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text('وضعیت: $status'),
                    trailing: Wrap(
                      children: [
                        IconButton(
                          tooltip: 'تأیید',
                          onPressed: status == 'approved' ? null : () => decide(row, true),
                          icon: Icon(Icons.verified_rounded, color: s.primary),
                        ),
                        IconButton(
                          tooltip: 'رد',
                          onPressed: status == 'rejected' ? null : () => decide(row, false),
                          icon: Icon(Icons.close_rounded, color: s.error),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class AccountSwitcherPage extends StatefulWidget {
  const AccountSwitcherPage({super.key});
  @override State<AccountSwitcherPage> createState()=>_AccountSwitcherPageState();
}
class _AccountSwitcherPageState extends State<AccountSwitcherPage>{
  List<String> emails=[]; String? active; bool loading=true;
  @override void initState(){super.initState();load();}
  Future<void> load()async{emails=await rememberedAccountEmails();active=supabase.auth.currentUser?.email?.toLowerCase();if(mounted)setState(()=>loading=false);}
  Future<void> select(String mail)async{
    if(mail.toLowerCase()==active){Navigator.pop(context);return;}
    final token=await _profileSecureAccounts.read(key:'account_refresh_${mail.toLowerCase()}');
    if(token==null||token.isEmpty){showMsg(context,'نشست ذخیره‌شده این حساب پیدا نشد.');return;}
    try{
      final res=await supabase.auth.setSession(token);
      if(res.session==null)throw const AuthException('نشست حساب منقضی شده است.');
      await rememberCurrentSession();await appTheme.loadForUser();
      if(mounted)Navigator.of(context).pop();
    }catch(e){if(mounted)showMsg(context,'تغییر حساب ناموفق بود: $e');}
  }
  Future<void> addAccount()async{
    if(emails.length>=3){showMsg(context,'حداکثر ۳ حساب مجاز است.');return;}
    await Navigator.push(context,MaterialPageRoute(builder:(_)=>LoginPage(addAccount:true)));
    if(mounted)await load();
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('تغییر حساب')),body:ListView(padding:const EdgeInsets.all(16),children:[
    if(loading)const Center(child:Padding(padding:EdgeInsets.all(30),child:CircularProgressIndicator())),
    if(!loading)...emails.map((mail)=>Card(child:ListTile(
      leading:CircleAvatar(child:Text(mail.isEmpty?'?':mail[0].toUpperCase())),
      title:Text(mail),subtitle:Text(mail.toLowerCase()==active?'حساب فعال':'حساب ذخیره‌شده'),
      trailing:mail.toLowerCase()==active?const Icon(Icons.check_circle_rounded):const Icon(Icons.touch_app_rounded),
      onTap:()=>select(mail),
    ))),
    if(!loading&&emails.length<3)Card(child:ListTile(leading:const Icon(Icons.add_circle_outline_rounded),title:Text('افزودن حساب ${emails.length+1}'),subtitle:const Text('ورود با ایمیل دیگر'),onTap:addAccount)),
  ]));
}
