import 'package:flutter/material.dart';

/// Shows a chat section from composer focus without rebuilding the parent
/// ChatPage or its message timeline.
class ChatFocusVisibility extends StatelessWidget {
  const ChatFocusVisibility({
    super.key,
    required this.focusNode,
    required this.visible,
    required this.child,
    this.showWhenFocused = false,
  });

  final FocusNode focusNode;
  final bool visible;
  final bool showWhenFocused;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: focusNode,
      child: child,
      builder: (context, child) {
        final focusMatches = focusNode.hasFocus == showWhenFocused;
        if (!visible || !focusMatches) return const SizedBox.shrink();
        return child!;
      },
    );
  }
}
