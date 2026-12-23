import 'package:arad_messenger/chat_ui/chat_message_patterns.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ChatMessagePatterns', () {
    test('recognizes audio, image and video paths with query strings', () {
      expect(ChatMessagePatterns.isAudioPath('/voice/note.m4a?token=abc'), isTrue);
      expect(ChatMessagePatterns.isAudioPath('/voice/note.opus'), isTrue);
      expect(ChatMessagePatterns.isImagePath('/media/photo.webp?width=640'), isTrue);
      expect(ChatMessagePatterns.isImagePath('/media/photo.txt'), isFalse);
      expect(ChatMessagePatterns.isVideoPath('/media/clip.mp4?download=1'), isTrue);
      expect(ChatMessagePatterns.isVideoPath('/media/clip.pdf'), isFalse);
    });

    test('extracts only supported internal and external links', () {
      expect(
        ChatMessagePatterns.firstInternalLink('دعوت: arad://invite?code=AB12'),
        isNotNull,
      );
      expect(
        ChatMessagePatterns.firstInternalLink('arad://channel/news'),
        isNotNull,
      );
      expect(
        ChatMessagePatterns.firstInternalLink('gapresan://user/@nasir'),
        isNotNull,
      );
      expect(
        ChatMessagePatterns.firstInternalLink('arad://conversation/abc-123'),
        isNotNull,
      );
      expect(
        ChatMessagePatterns.firstInternalLink('arad://unsupported/path'),
        isNull,
      );
      expect(
        ChatMessagePatterns.firstHttpLink('مشاهده https://example.com/a'),
        isNotNull,
      );
      expect(
        ChatMessagePatterns.firstHttpLink('www.example.com/path'),
        isNotNull,
      );
      expect(ChatMessagePatterns.stripWww('www.example.com'), 'example.com');
      expect(ChatMessagePatterns.stripWww('example.com'), 'example.com');
    });

    test('recognizes compact URL-safe invite codes without changing case', () {
      final code = 'Ab12Cd34_XyZ';
      expect(RegExp(r'^[A-Za-z0-9_-]{12}$').hasMatch(code), isTrue);
      expect(RegExp(r'^[A-Za-z0-9_-]{12}$').hasMatch('Ab12Cd34/XyZ'), isFalse);
      expect(RegExp(r'^[A-Za-z0-9_-]{12}$').hasMatch('Ab12Cd34_Xy'), isFalse);
    });

    test('recognizes ludo invites and sticker payloads', () {
      final invite = ChatMessagePatterns.ludoInvite(
        '[[GAPRESAN_LUDO_INVITE]]123e4567-e89b-12d3-a456-426614174000|123456',
      );
      expect(invite, isNotNull);
      expect(invite?.group(2), '123456');

      final sticker = ChatMessagePatterns.sticker('[[ARAD_STICKER]]✨|سلام');
      expect(sticker, isNotNull);
      expect(sticker?.group(1), '✨');
      expect(sticker?.group(2), 'سلام');
    });
  });
}
