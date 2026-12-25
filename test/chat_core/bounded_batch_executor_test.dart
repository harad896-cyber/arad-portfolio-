import 'package:arad_messenger/chat_core/bounded_batch_executor.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BoundedBatchExecutor', () {
    test('preserves order and limits concurrent operations', () async {
      var active = 0;
      var peakActive = 0;
      final values = await BoundedBatchExecutor.mapInBatches<int, int>(
        items: [1, 2, 3, 4, 5, 6, 7],
        batchSize: 3,
        action: (value) async {
          active++;
          if (active > peakActive) peakActive = active;
          await Future<void>.delayed(Duration(milliseconds: value));
          active--;
          return value * 10;
        },
      );
      expect(values, [10, 20, 30, 40, 50, 60, 70]);
      expect(peakActive, 3);
      expect(active, 0);
    });

    test('returns an empty list for empty input', () async {
      var calls = 0;
      final values = await BoundedBatchExecutor.mapInBatches<int, int>(
        items: const [],
        batchSize: 2,
        action: (value) async { calls++; return value; },
      );
      expect(values, isEmpty);
      expect(calls, 0);
    });

    test('rejects a non-positive batch size', () {
      expect(
        () => BoundedBatchExecutor.mapInBatches<int, int>(
          items: const [1],
          batchSize: 0,
          action: (value) async => value,
        ),
        throwsArgumentError,
      );
    });
  });
}
