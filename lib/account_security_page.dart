import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AccountSecurityPage extends StatefulWidget {
  const AccountSecurityPage({super.key});
  @override
  State<AccountSecurityPage> createState() => _AccountSecurityPageState();
}

class _AccountSecurityPageState extends State<AccountSecurityPage> {
  final _email = TextEditingController();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _busyEmail = false;
  bool _busyPassword = false;
  bool _hideCurrent = true;
  bool _hideNext = true;
  bool _hideConfirm = true;

  SupabaseClient get _db => Supabase.instance.client;

  String _friendlyAuthError(String value) {
    final lower = value.toLowerCase();
    if (lower.contains('535') || lower.contains('badcredentials') || lower.contains('gsmtp')) {
      return 'سرویس ارسال ایمیل سرور اجازه ارسال نداد. مدیر پروژه باید تنظیمات SMTP را اصلاح کند.';
    }
    if (lower.contains('email rate limit')) {
      return 'تعداد درخواست‌های ایمیل زیاد شده است. کمی صبر کنید و دوباره تلاش کنید.';
    }
    return value;
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  void initState() {
    super.initState();
    _email.text = _db.auth.currentUser?.email ?? '';
  }

  @override
  void dispose() {
    _email.dispose();
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _changeEmail() async {
    final user = _db.auth.currentUser;
    final nextEmail = _email.text.trim().toLowerCase();
    if (user == null) {
      _message('ابتدا وارد حساب شوید.');
      return;
    }
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(nextEmail)) {
      _message('ایمیل جدید معتبر نیست.');
      return;
    }
    if (nextEmail == (user.email ?? '').trim().toLowerCase()) {
      _message('این همان ایمیل فعلی حساب است.');
      return;
    }
    setState(() => _busyEmail = true);
    try {
      await _db.auth.updateUser(UserAttributes(email: nextEmail))
          .timeout(const Duration(seconds: 20));
      _message('درخواست تغییر ایمیل ثبت شد. صندوق ورودی ایمیل جدید را برای تأیید بررسی کنید.');
    } on AuthException catch (e) {
      _message('تغییر ایمیل انجام نشد: ' + _friendlyAuthError(e.message));
    } catch (e) {
      _message('تغییر ایمیل انجام نشد: ' + _friendlyAuthError(e.toString()));
    } finally {
      if (mounted) setState(() => _busyEmail = false);
    }
  }

  Future<void> _changePassword() async {
    final user = _db.auth.currentUser;
    final current = _current.text;
    final next = _next.text;
    if (user == null || (user.email ?? '').isEmpty) {
      _message('این حساب ایمیل ورود ندارد یا نشست آن معتبر نیست.');
      return;
    }
    if (current.isEmpty) {
      _message('رمز عبور فعلی را وارد کنید.');
      return;
    }
    if (next.length < 8 ||
        !RegExp(r'[A-Z]').hasMatch(next) ||
        !RegExp(r'[0-9]').hasMatch(next)) {
      _message('رمز جدید باید حداقل ۸ کاراکتر و شامل یک حرف بزرگ و یک عدد باشد.');
      return;
    }
    if (next != _confirm.text) {
      _message('تکرار رمز جدید یکسان نیست.');
      return;
    }
    if (next == current) {
      _message('رمز جدید باید با رمز فعلی متفاوت باشد.');
      return;
    }
    setState(() => _busyPassword = true);
    try {
      await _db.auth.updateUser(UserAttributes(
        password: next,
        currentPassword: current,
      )).timeout(const Duration(seconds: 20));
      _current.clear();
      _next.clear();
      _confirm.clear();
      _message('رمز عبور با موفقیت تغییر کرد.');
    } on AuthException catch (e) {
      _message('تغییر رمز عبور انجام نشد: ' + e.message);
    } catch (e) {
      _message('تغییر رمز عبور انجام نشد: ' + e.toString());
    } finally {
      if (mounted) setState(() => _busyPassword = false);
    }
  }

  Widget _passwordField(
    TextEditingController controller,
    String label,
    bool hidden,
    VoidCallback toggle,
  ) {
    return TextField(
      controller: controller,
      obscureText: hidden,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: const Icon(Icons.lock_outline_rounded),
        suffixIcon: IconButton(
          onPressed: toggle,
          icon: Icon(hidden ? Icons.visibility_rounded : Icons.visibility_off_rounded),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = _db.auth.currentUser;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('امنیت حساب')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Row(children: [
                    Icon(Icons.alternate_email_rounded),
                    SizedBox(width: 9),
                    Text('تغییر ایمیل ورود', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                  ]),
                  const SizedBox(height: 8),
                  Text(
                    'ایمیل فعلی: ' + (user?.email ?? 'نامشخص'),
                    textDirection: TextDirection.ltr,
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'ایمیل جدید',
                      prefixIcon: Icon(Icons.email_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _busyEmail ? null : _changeEmail,
                    icon: _busyEmail
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.mark_email_read_outlined),
                    label: const Text('ارسال درخواست تأیید ایمیل'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Row(children: [
                    Icon(Icons.password_rounded),
                    SizedBox(width: 9),
                    Text('تغییر رمز عبور', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                  ]),
                  const SizedBox(height: 8),
                  const Text('برای امنیت حساب، ابتدا رمز فعلی بررسی می‌شود.'),
                  const SizedBox(height: 12),
                  _passwordField(_current, 'رمز عبور فعلی', _hideCurrent,
                      () => setState(() => _hideCurrent = !_hideCurrent)),
                  const SizedBox(height: 10),
                  _passwordField(_next, 'رمز عبور جدید', _hideNext,
                      () => setState(() => _hideNext = !_hideNext)),
                  const SizedBox(height: 10),
                  _passwordField(_confirm, 'تکرار رمز جدید', _hideConfirm,
                      () => setState(() => _hideConfirm = !_hideConfirm)),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _busyPassword ? null : _changePassword,
                    icon: _busyPassword
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.shield_outlined),
                    label: const Text('ذخیره رمز جدید'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
