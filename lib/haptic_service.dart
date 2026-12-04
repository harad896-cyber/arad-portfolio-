import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Central, fail-safe tactile feedback for GapResan interactions.
/// Android does not require a runtime permission prompt for VIBRATE.
abstract final class HapticService {
  static Future<void> selection() => _run(HapticFeedback.selectionClick);
  static Future<void> light() => _run(HapticFeedback.lightImpact);
  static Future<void> medium() => _run(HapticFeedback.mediumImpact);
  static Future<void> heavy() => _run(HapticFeedback.heavyImpact);
  static Future<void> success() => _run(() => HapticFeedback.vibrate());
  static Future<void> warning() => _run(HapticFeedback.mediumImpact);

  static Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } on PlatformException catch (error, stack) {
      // Haptics are optional; disabled device settings or unsupported hardware
      // must never interrupt the user action.
      debugPrint('GapResan haptic unavailable: $error');
      debugPrintStack(stackTrace: stack);
    } catch (error, stack) {
      debugPrint('GapResan haptic failure: $error');
      debugPrintStack(stackTrace: stack);
    }
  }
}
