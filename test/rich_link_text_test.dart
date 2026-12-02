import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:arad_messenger/chat_ui/rich_link_text.dart';

void main() {
  testWidgets('renders usernames and URLs as tappable blue links', (tester) async {
    final opened = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: GapresanLinkText(
          text: 'سلام @gap_user و https://arad-messenger.app/u/gap_user',
          onOpen: opened.add,
        ),
      ),
    ));

    expect(find.text('@gap_user'), findsOneWidget);
    expect(find.text('https://arad-messenger.app/u/gap_user'), findsOneWidget);
    await tester.tap(find.text('@gap_user'));
    await tester.pump();
    expect(opened, ['@gap_user']);
  });
}
