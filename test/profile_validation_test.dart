import 'package:flutter_test/flutter_test.dart';
import 'package:arad_messenger/chat_core/profile_validation.dart';

void main() {
  group('ProfileValidation', () {
    test('normalizes an optional @username', () {
      expect(ProfileValidation.normalizeUsername(' @Arad_123 '), 'arad_123');
    });

    test('accepts a valid profile and an empty optional username', () {
      expect(ProfileValidation.validate(
        displayName: 'آراد',
        username: '',
        bio: 'سلام',
        profileStatus: 'آنلاین',
        statusEmoji: '✨',
        nameEmoji: '🌱',
      ), isNull);
    });

    test('rejects an empty display name', () {
      expect(ProfileValidation.validate(
        displayName: '  ',
        username: '',
        bio: '',
        profileStatus: '',
        statusEmoji: '',
        nameEmoji: '',
      ), 'نام نمایشی را وارد کنید.');
    });

    test('rejects malformed usernames', () {
      expect(ProfileValidation.validate(
        displayName: 'آراد',
        username: 'ab!',
        bio: '',
        profileStatus: '',
        statusEmoji: '',
        nameEmoji: '',
      ), contains('آیدی باید'));
    });

    test('allows editing name and bio when an unchanged legacy username is short', () {
      expect(ProfileValidation.validate(
        displayName: 'نام تازه',
        username: 'old',
        currentUsername: 'old',
        bio: 'بیوی تازه',
        profileStatus: '',
        statusEmoji: '',
        nameEmoji: '',
      ), isNull);
    });

    test('still rejects a newly changed username below the minimum length', () {
      expect(ProfileValidation.validate(
        displayName: 'نام تازه',
        username: 'new',
        currentUsername: 'existing_handle',
        bio: '',
        profileStatus: '',
        statusEmoji: '',
        nameEmoji: '',
      ), contains('آیدی باید'));
    });

    test('accepts a bio at the 150-character limit', () {
      expect(ProfileValidation.validate(
        displayName: 'آراد',
        username: '',
        bio: List.filled(150, 'ب').join(),
        profileStatus: '',
        statusEmoji: '',
        nameEmoji: '',
      ), isNull);
    });

    test('rejects bio text beyond the 150-character limit', () {
      expect(ProfileValidation.validate(
        displayName: 'آراد',
        username: '',
        bio: List.filled(151, 'ب').join(),
        profileStatus: '',
        statusEmoji: '',
        nameEmoji: '',
      ), contains('بیوگرافی'));
    });

    test('counts emoji as Unicode code points, not UTF-16 units', () {
      expect(ProfileValidation.validate(
        displayName: 'آراد',
        username: '',
        bio: '',
        profileStatus: '',
        statusEmoji: '👨‍👩‍👧‍👦',
        nameEmoji: '',
      ), isNull);
    });
  });
}
