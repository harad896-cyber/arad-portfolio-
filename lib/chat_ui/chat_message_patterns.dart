/// Compiled message-content matchers shared by every visible chat bubble.
///
/// Keeping these expressions outside the row builder avoids recompiling the
/// same regular expressions whenever a message enters the viewport.
class ChatMessagePatterns {
  ChatMessagePatterns._();

  static final RegExp _audioPath =
      RegExp(r'\.(m4a|aac|mp3|ogg|opus|wav)(\?|$)');
  static final RegExp _imagePath =
      RegExp(r'\.(jpe?g|png|webp|gif)(\?|$)');
  static final RegExp _videoPath =
      RegExp(r'\.(mp4|mov|webm|mkv)(\?|$)');
  // Keep the fast-path recognizer aligned with the richer in-chat link parser.
  // Include channel/profile/conversation routes and both supported app schemes.
  static final RegExp _internalLink = RegExp(
    r'(?:arad|gapresan)://(?:invite(?:\\?[^\\s]*)?|group/[^\\s]+|channel/[^\\s]+|chat/[^\\s]+|conversation/[^\\s]+|user/[^\\s]+|profile/[^\\s]+)',
    caseSensitive: false,
  );
  static final RegExp _httpLink =
      RegExp(r'(?:https?://|www\\.)\\S+', caseSensitive: false);
  static final RegExp _ludoInvite =
      RegExp(r'^\[\[GAPRESAN_LUDO_INVITE\]\]([0-9a-fA-F-]+)\|(\d{6})$');
  static final RegExp _sticker =
      RegExp(r'^\[\[ARAD_STICKER\]\](.*?)\|(.*)$');
  static final RegExp _wwwPrefix = RegExp(r'^www\.');

  static bool isAudioPath(String value) => _audioPath.hasMatch(value);
  static bool isImagePath(String value) => _imagePath.hasMatch(value);
  static bool isVideoPath(String value) => _videoPath.hasMatch(value);

  static Match? firstInternalLink(String value) =>
      _internalLink.firstMatch(value);

  static Match? firstHttpLink(String value) => _httpLink.firstMatch(value);

  static Match? ludoInvite(String value) => _ludoInvite.firstMatch(value);

  static Match? sticker(String value) => _sticker.firstMatch(value);

  static String stripWww(String host) => host.replaceFirst(_wwwPrefix, '');
}
