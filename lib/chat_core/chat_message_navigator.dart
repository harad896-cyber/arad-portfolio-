import 'package:flutter/material.dart';

/// Reveals a lazy chat-timeline row by index, then aligns its exact bounds.
///
/// ListView.builder only creates contexts near the viewport. The estimated
/// first jump materializes distant rows; ensureVisible performs the precise
/// final movement once the target has been built.
class ChatMessageNavigator {
  ChatMessageNavigator._();

  static double estimateOffset({
    required double maxScrollExtent,
    required int itemIndex,
    required int itemCount,
  }) {
    if (maxScrollExtent <= 0 || itemCount <= 1) return 0;
    final safeIndex = itemIndex.clamp(0, itemCount - 1);
    return (maxScrollExtent * safeIndex / (itemCount - 1)).toDouble();
  }

  static Future<bool> reveal({
    required ScrollController controller,
    required int itemIndex,
    required int itemCount,
    required BuildContext? Function() targetContext,
    bool animate = true,
  }) async {
    if (!controller.hasClients || itemCount <= 0) return false;

    var target = targetContext();
    if (target == null) {
      final position = controller.position;
      final offset = estimateOffset(
        maxScrollExtent: position.maxScrollExtent,
        itemIndex: itemIndex,
        itemCount: itemCount,
      );
      final estimated = offset.clamp(position.minScrollExtent, position.maxScrollExtent).toDouble();
      if (animate) {
        await controller.animateTo(
          estimated,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        );
      } else {
        controller.jumpTo(estimated);
      }
      await WidgetsBinding.instance.endOfFrame;
      target = targetContext();
    }

    if (target == null) return false;
    await Scrollable.ensureVisible(
      target,
      duration: animate ? const Duration(milliseconds: 360) : Duration.zero,
      curve: Curves.easeOutCubic,
      alignment: .48,
    );
    return true;
  }
}
