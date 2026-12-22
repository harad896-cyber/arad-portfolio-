/// Runs asynchronous work in bounded batches while preserving input order.
/// A small concurrency limit avoids flooding the network or backend.
class BoundedBatchExecutor {
  const BoundedBatchExecutor._();

  static Future<List<R>> mapInBatches<T, R>({
    required Iterable<T> items,
    required int batchSize,
    required Future<R> Function(T item) action,
  }) async {
    if (batchSize < 1) {
      throw ArgumentError.value(batchSize, 'batchSize', 'Must be positive.');
    }
    final input = List<T>.of(items, growable: false);
    final output = <R>[];
    for (var start = 0; start < input.length; start += batchSize) {
      final end = start + batchSize < input.length ? start + batchSize : input.length;
      output.addAll(await Future.wait(input.sublist(start, end).map(action)));
    }
    return output;
  }
}
