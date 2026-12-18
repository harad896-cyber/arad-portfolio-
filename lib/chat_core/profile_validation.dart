/// Pure validation rules shared by profile forms and unit tests.
class ProfileValidation {
  ProfileValidation._();

  static String normalizeUsername(String value) =>
      value.trim().replaceFirst('@', '').toLowerCase();

  /// Returns a Persian validation message, or null when all fields are valid.
  static String? validate({
    required String displayName,
    required String username,
    required String bio,
    required String profileStatus,
    required String statusEmoji,
    required String nameEmoji,
    String currentUsername = '',
  }) {
    final name = displayName.trim();
    final handle = normalizeUsername(username);
    if (name.isEmpty) return 'نام نمایشی را وارد کنید.';
    if (name.runes.length > 50) return 'نام نمایشی نباید بیشتر از ۵۰ نویسه باشد.';
    // Existing legacy handles are not a reason to block unrelated name/bio edits.
    // Apply the current 5-32 character rule only when the user changes the handle.
    if (handle.isNotEmpty &&
        handle != normalizeUsername(currentUsername) &&
        !RegExp(r'^[a-z0-9_]{5,32}
      return 'آیدی باید ۵ تا ۳۲ کاراکتر و فقط شامل حروف انگلیسی، عدد و زیرخط باشد.';
    }
    if (bio.runes.length > 150) return 'بیوگرافی نباید بیشتر از ۱۵۰ نویسه باشد.';
    if (profileStatus.runes.length > 70) return 'وضعیت نباید بیشتر از ۷۰ نویسه باشد.';
    if (statusEmoji.runes.length > 16 || nameEmoji.runes.length > 16) {
      return 'تعداد نویسه‌های ایموجی بیش از حد مجاز است.';
    }
    return null;
  }
}
).hasMatch(handle)) {
      return 'آیدی باید ۵ تا ۳۲ کاراکتر و فقط شامل حروف انگلیسی، عدد و زیرخط باشد.';
    }
    if (bio.runes.length > 150) return 'بیوگرافی نباید بیشتر از ۱۵۰ نویسه باشد.';
    if (profileStatus.runes.length > 70) return 'وضعیت نباید بیشتر از ۷۰ نویسه باشد.';
    if (statusEmoji.runes.length > 16 || nameEmoji.runes.length > 16) {
      return 'تعداد نویسه‌های ایموجی بیش از حد مجاز است.';
    }
    return null;
  }
}
