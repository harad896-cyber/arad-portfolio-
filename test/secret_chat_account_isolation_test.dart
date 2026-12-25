import 'package:flutter_test/flutter_test.dart';
import 'package:arad_messenger/secret_chat.dart';

void main() {
  test('Secret Chat secure-storage keys are isolated by account', () {
    expect(
      E2eeService.privateStorageKeyForUser('account-a'),
      isNot(E2eeService.privateStorageKeyForUser('account-b')),
    );
    expect(
      E2eeService.publicStorageKeyForUser('account-a'),
      isNot(E2eeService.publicStorageKeyForUser('account-b')),
    );
  });
}
