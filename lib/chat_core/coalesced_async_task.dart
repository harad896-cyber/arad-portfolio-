import 'dart:async';

/// Coalesces overlapping refresh requests into one active operation and at
/// most one trailing operation. When many requests arrive during a refresh,
/// only the latest requested task is retained for the follow-up pass.
///
/// A failed pass does not discard a newer refresh request. The latest pending
/// task is still drained, then the first error is rethrown to the caller.
class CoalescedAsyncTask {
  Future<void>? _active;
  Future<void> Function()? _pending;

  Future<void> run(Future<void> Function() task) {
    final active = _active;
    if (active != null) {
      _pending = task;
      return active;
    }

    final completer = Completer<void>();
    _active = completer.future;
    unawaited(_drain(task, completer));
    return completer.future;
  }

  Future<void> _drain(
    Future<void> Function() firstTask,
    Completer<void> completer,
  ) async {
    Object? firstError;
    StackTrace? firstStackTrace;

    try {
      var task = firstTask;
      while (true) {
        _pending = null;
        try {
          await task();
        } catch (error, stackTrace) {
          firstError ??= error;
          firstStackTrace ??= stackTrace;
        }

        final pending = _pending;
        if (pending == null) break;
        task = pending;
      }

      if (firstError != null) {
        completer.completeError(firstError, firstStackTrace!);
      } else {
        completer.complete();
      }
    } catch (error, stackTrace) {
      // Protect the shared future from an unexpected drain-level failure.
      if (!completer.isCompleted) {
        completer.completeError(error, stackTrace);
      }
    } finally {
      _active = null;
      _pending = null;
    }
  }
}
