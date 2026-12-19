import 'package:flutter_test/flutter_test.dart';
import 'package:arad_messenger/chat_core/phone_number_validation.dart';

void main() {
  group('isValidE164PhoneNumber', () {
    test('accepts international E.164 numbers', () {
      expect(isValidE164PhoneNumber('+14155552671'), isTrue);
      expect(isValidE164PhoneNumber('+4915123456789'), isTrue);
    });

    test('trims surrounding whitespace but does not rewrite local numbers', () {
      expect(isValidE164PhoneNumber('  +14155552671  '), isTrue);
      expect(isValidE164PhoneNumber('4155552671'), isFalse);
    });

    test('rejects malformed and out-of-range numbers', () {
      expect(isValidE164PhoneNumber(''), isFalse);
      expect(isValidE164PhoneNumber('+0123456789'), isFalse);
      expect(isValidE164PhoneNumber('+1234567'), isFalse);
      expect(isValidE164PhoneNumber('+1234567890123456'), isFalse);
      expect(isValidE164PhoneNumber('+1 415 555 2671'), isFalse);
    });
  });
}
