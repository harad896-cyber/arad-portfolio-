import 'package:flutter_test/flutter_test.dart';
import 'package:arad_messenger/chat_core/phone_number_validation.dart';

void main() {
  group('E.164 phone validation', () {
    test('accepts international numbers with a leading plus', () {
      expect(isValidE164PhoneNumber('+4915123456789'), isTrue);
      expect(isValidE164PhoneNumber('+12025550123'), isTrue);
    });

    test('rejects local, malformed, and out-of-range numbers', () {
      expect(isValidE164PhoneNumber('015123456789'), isFalse);
      expect(isValidE164PhoneNumber('+0123456789'), isFalse);
      expect(isValidE164PhoneNumber('+123'), isFalse);
      expect(isValidE164PhoneNumber('+12345678901234567'), isFalse);
      expect(isValidE164PhoneNumber('+49 151 23456789'), isFalse);
    });
  });
}
