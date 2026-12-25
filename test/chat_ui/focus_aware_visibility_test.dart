import 'package:arad_messenger/chat_ui/focus_aware_visibility.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'composer focus updates only the focus-aware region',
    (tester) async {
      final focusNode = FocusNode();
      var parentBuilds = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              parentBuilds++;
              return Scaffold(
                body: Column(
                  children: [
                    SizedBox(
                      height: 48,
                      child: TextField(
                        focusNode: focusNode,
                        decoration: const InputDecoration(
                          hintText: 'composer',
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                    ChatFocusVisibility(
                      focusNode: focusNode,
                      visible: true,
                      child: const Text('quick-actions'),
                    ),
                    ChatFocusVisibility(
                      focusNode: focusNode,
                      visible: true,
                      showWhenFocused: true,
                      child: const Text('focused-actions'),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );

      expect(find.text('quick-actions'), findsOneWidget);
      expect(find.text('focused-actions'), findsNothing);
      final buildsBeforeFocus = parentBuilds;

      focusNode.requestFocus();
      await tester.pumpAndSettle();

      expect(focusNode.hasFocus, isTrue);
      expect(find.text('quick-actions'), findsNothing);
      expect(find.text('focused-actions'), findsOneWidget);
      expect(parentBuilds, buildsBeforeFocus);

      focusNode.unfocus();
      await tester.pumpAndSettle();

      expect(find.text('quick-actions'), findsOneWidget);
      expect(find.text('focused-actions'), findsNothing);
      expect(parentBuilds, buildsBeforeFocus);

      focusNode.dispose();
    },
  );
}
