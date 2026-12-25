import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('long press opens message reply actions', (tester) async {
    var replyActionsOpened = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              GestureDetector(
                key: const ValueKey('message'),
                onLongPress: () => replyActionsOpened++,
                child: const SizedBox(
                  height: 72,
                  child: Center(child: Text('message')),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.longPress(find.byKey(const ValueKey('message')));
    await tester.pumpAndSettle();

    expect(replyActionsOpened, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('vertical list scrolling does not trigger reply actions', (tester) async {
    var replyActionsOpened = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: List.generate(
              12,
              (index) => GestureDetector(
                onLongPress: () => replyActionsOpened++,
                child: SizedBox(
                  height: 72,
                  child: Center(child: Text('message $index')),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.drag(find.text('message 0'), const Offset(0, -90));
    await tester.pumpAndSettle();

    expect(replyActionsOpened, 0);
    expect(tester.takeException(), isNull);
  });
}
