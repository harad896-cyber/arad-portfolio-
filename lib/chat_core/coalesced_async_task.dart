import 'dart:async';

/// Coalesces overlapping refresh requests into one active operation and at
/// most one trailing operation. When many requests arrive during a refresh,
/// only the latest requested task is retained for the follow-up pass.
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
    try {
      var task = firstTask;
      while (true) {
        _pending = null;
        await task();
        final pending = _pending;
        if (pending == null) break;
        task = pending;
      }
      completer.complete();
    } catch (error, stackTrace) {
      completer.completeError(error, stackTrace);
    } finally {
      _active = null;
      _pending = null;
    }
  }
}
