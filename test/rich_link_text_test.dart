import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:arad_messenger/chat_ui/rich_link_text.dart';

void main() {
  testWidgets('renders @usernames, web URLs and Gapresan links as tappable links',
      (tester) async {
    final opened = <String>[];
    const message = 'سلام @sample_user لینک https://arad-messenger.app/g/news و arad://channel/news';
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: GapresanLinkText(
          text: message,
          onOpen: opened.add,
        ),
      ),
    ));

    final username = find.text('@sample_user');
    final groupUrl = find.text('https://arad-messenger.app/g/news');
    final channelUrl = find.text('arad://channel/news');
    expect(username, findsOneWidget);
    expect(groupUrl, findsOneWidget);
    expect(channelUrl, findsOneWidget);

    await tester.tap(username);
    await tester.pump();
    await tester.tap(groupUrl);
    await tester.pump();
    await tester.tap(channelUrl);
    await tester.pump();

    expect(opened, [
      '@sample_user',
      'https://arad-messenger.app/g/news',
      'arad://channel/news',
    ]);
  });

  testWidgets('keeps punctuation outside the tappable link', (tester) async {
    final opened = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: GapresanLinkText(
          text: 'پروفایل @sample_user،',
          onOpen: opened.add,
        ),
      ),
    ));

    await tester.tap(find.text('@sample_user'));
    await tester.pump();
    expect(opened, ['@sample_user']);
  });
}
