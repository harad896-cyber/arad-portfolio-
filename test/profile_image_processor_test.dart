import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:arad_messenger/profile_image_processor.dart';

void main() {
  group('ProfileImageProcessor', () {
    test('creates a square JPEG no larger than 512px and 200KB', () {
      final source = img.Image(width: 900, height: 600);
      final input = Uint8List.fromList(img.encodeJpg(source, quality: 95));
      final output = ProfileImageProcessor.compressToJpeg(input);
      final decoded = img.decodeJpg(output);

      expect(decoded, isNotNull);
      expect(decoded!.width, 512);
      expect(decoded.height, 512);
      expect(output.length, lessThanOrEqualTo(ProfileImageProcessor.maxOutputBytes));
    });

    test('rejects files above the pre-compression size limit', () {
      final input = Uint8List(ProfileImageProcessor.maxInputBytes + 1);
      expect(
        () => ProfileImageProcessor.compressToJpeg(input),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects data that is not a supported image', () {
      expect(
        () => ProfileImageProcessor.compressToJpeg(Uint8List.fromList([1, 2, 3, 4])),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
