import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:arad_messenger/main.dart';

void main() {
  testWidgets('horizontal swipe on a message starts reply', (tester) async {
    var replies = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: ReplySwipeToReply(
              onReply: () => replies++,
              child: const SizedBox(
                key: ValueKey('reply-message'),
                width: 260,
                height: 72,
                child: ColoredBox(color: Colors.blue, child: Center(child: Text('message'))),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.drag(find.byKey(const ValueKey('reply-message')), const Offset(82, 0));
    await tester.pumpAndSettle();

    expect(replies, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('vertical message drag does not trigger reply', (tester) async {
    var replies = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: ReplySwipeToReply(
              onReply: () => replies++,
              child: const SizedBox(
                key: ValueKey('vertical-message'),
                width: 260,
                height: 72,
                child: ColoredBox(color: Colors.blue, child: Center(child: Text('message'))),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.drag(find.byKey(const ValueKey('vertical-message')), const Offset(0, -82));
    await tester.pumpAndSettle();

    expect(replies, 0);
    expect(tester.takeException(), isNull);
  });
}
