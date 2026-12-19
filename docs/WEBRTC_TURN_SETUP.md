# تنظیم امن تماس‌های WebRTC در گپ‌رسان

این بخش برای تماس یک‌به‌یک Flutter فعلی است. TURN credential هرگز داخل سورس، APK، فایل وب یا متغیرهای build قرار نمی‌گیرد؛ اعتبارنامه کوتاه‌عمر از Supabase Edge Function گرفته می‌شود.

## ۱. تنظیم سرور TURN

یک سرور coturn یا سرویس TURN سازگار با REST authentication تهیه کنید. در coturn، REST authentication را فعال کنید و `static-auth-secret` را با یک مقدار تصادفی قوی تنظیم کنید. همان مقدار باید فقط در Secretهای Supabase ذخیره شود.

نمونه تنظیم مفهومی coturn:

```ini
fingerprint
use-auth-secret
static-auth-secret=REPLACE_WITH_RANDOM_SECRET
realm=turn.example.com
listening-port=3478
tls-listening-port=5349
```

برای محیط واقعی TLS و پورت‌های باز فایروال را طبق ارائه‌دهنده TURN تنظیم کنید. مقدار Secret را در GitHub، کد برنامه یا log قرار ندهید.

## ۲. تنظیم Supabase Function Secrets

از ریشه مخزن اجرا کنید:

```bash
supabase secrets set TURN_URLS="turn:turn.example.com:3478,turns:turn.example.com:5349"
supabase secrets set TURN_SHARED_SECRET="REPLACE_WITH_THE_SAME_COTURN_SECRET"
supabase secrets set TURN_TTL_SECONDS="600"
```

`TURN_URLS` فقط آدرس‌های `turn:` و `turns:` را می‌پذیرد. مدت اعتبار بین ۶۰ تا ۳۶۰۰ ثانیه محدود می‌شود.

## ۳. انتشار Edge Function

```bash
supabase functions deploy get-turn-credentials
```

تابع فقط درخواست POST دارای نشست معتبر Supabase را می‌پذیرد. نام کاربری TURN به شکل `expiry:user-id` ساخته می‌شود و رمز با HMAC-SHA1 مطابق روش REST coturn محاسبه می‌شود.

## ۴. اجرای تست‌ها

```bash
flutter pub get
dart format lib/chat_core/rtc_ice_config.dart lib/call_session.dart test/rtc_ice_config_test.dart
flutter test test/rtc_ice_config_test.dart
flutter analyze
```

## ۵. نکات عیب‌یابی

- اگر Edge Function یا TURN در دسترس نباشد، برنامه با STUN ادامه می‌دهد؛ ممکن است پشت بعضی NATها تماس برقرار نشود.
- در پاسخ تابع، `expires_at` زمان انقضای اعتبارنامه است؛ اعتبارنامه را در log ثبت نکنید.
- برای تست واقعی، دو دستگاه را روی شبکه‌های متفاوت (مثلاً Wi-Fi و اینترنت موبایل) امتحان کنید.
- تماس گروهی در این پیاده‌سازی نیست؛ این تنظیم برای تماس یک‌به‌یک است.