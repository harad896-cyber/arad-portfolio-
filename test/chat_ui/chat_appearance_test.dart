import 'package:flutter_test/flutter_test.dart';
import 'package:arad_messenger/chat_ui/chat_appearance.dart';

void main() {
  test('outgoing message palette has labeled high-contrast choices', () {
    expect(gapResanOutgoingBubblePalette.keys,
      containsAll(['teal', 'blue', 'purple', 'orange', 'rose', 'indigo', 'graphite']));
    expect(gapResanOutgoingBubbleLabels.keys,
      containsAll(gapResanOutgoingBubblePalette.keys));
    for (final color in gapResanOutgoingBubblePalette.values) {
      expect(color.alpha, 255);
    }
  });

  test('unknown palette keys safely fall back to teal', () {
    expect(
      gapResanOutgoingBubbleColor('unknown'),
      gapResanOutgoingBubblePalette['teal'],
    );
  });
}
