import 'dart:async';

import 'package:arad_messenger/chat_core/coalesced_async_task.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CoalescedAsyncTask', () {
    test('collapses overlapping refreshes into one latest trailing run', () async {
      final gate = CoalescedAsyncTask();
      final firstStarted = Completer<void>();
      final releaseFirst = Completer<void>();
      var firstCalls = 0;
      var secondCalls = 0;
      var latestCalls = 0;

      final first = gate.run(() async {
        firstCalls++;
        firstStarted.complete();
        await releaseFirst.future;
      });
      await firstStarted.future;

      final overlapping = gate.run(() async {
        secondCalls++;
      });
      final latest = gate.run(() async {
        latestCalls++;
      });

      expect(identical(first, overlapping), isTrue);
      expect(identical(first, latest), isTrue);
      releaseFirst.complete();
      await first;

      expect(firstCalls, 1);
      expect(secondCalls, 0);
      expect(latestCalls, 1);
    });

    test(
      'runs the latest pending refresh even when the active pass fails',
      () async {
        final gate = CoalescedAsyncTask();
        final firstStarted = Completer<void>();
        final releaseFirst = Completer<void>();
        var latestCalls = 0;

        final first = gate.run(() async {
          firstStarted.complete();
          await releaseFirst.future;
          throw StateError('temporary refresh failure');
        });
        await firstStarted.future;

        unawaited(gate.run(() async {
          latestCalls++;
        }));
        releaseFirst.complete();

        await expectLater(first, throwsStateError);
        expect(latestCalls, 1);

        var recovered = false;
        await gate.run(() async => recovered = true);
        expect(recovered, isTrue);
      },
    );

    test('runs a later request after the active task completes', () async {
      final gate = CoalescedAsyncTask();
      var calls = 0;

      await gate.run(() async => calls++);
      await gate.run(() async => calls++);

      expect(calls, 2);
    });

    test('releases the gate after a failed task', () async {
      final gate = CoalescedAsyncTask();
      await expectLater(
        gate.run(() async => throw StateError('failure')),
        throwsStateError,
      );

      var recovered = false;
      await gate.run(() async => recovered = true);
      expect(recovered, isTrue);
    });
  });
}
