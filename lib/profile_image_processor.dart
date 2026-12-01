import 'dart:typed_data';
import 'package:image/image.dart' as img;

/// آماده‌سازی عکس پروفایل با برش مربعی و خروجی کم‌حجم.
class ProfileImageProcessor {
  static const int maxInputBytes = 5 * 1024 * 1024;
  static const int maxOutputBytes = 200 * 1024;
  static const int maxDimension = 512;

  static Uint8List compressToJpeg(Uint8List input) {
    if (input.isEmpty || input.length > maxInputBytes) {
      throw const FormatException('حجم عکس باید کمتر از ۵ مگابایت باشد.');
    }

    final decoded = img.decodeImage(input);
    if (decoded == null) {
      throw const FormatException('فرمت عکس قابل شناسایی نیست.');
    }

    // عکس به شکل مربع از مرکز برش می‌خورد و در آواتار دایره‌ای نمایش داده می‌شود.
    final side = decoded.width < decoded.height ? decoded.width : decoded.height;
    final cropped = img.copyCrop(
      decoded,
      x: (decoded.width - side) ~/ 2,
      y: (decoded.height - side) ~/ 2,
      width: side,
      height: side,
    );

    var dimension = cropped.width > maxDimension ? maxDimension : cropped.width;
    while (dimension >= 160) {
      final resized = dimension == cropped.width
          ? cropped
          : img.copyResize(cropped, width: dimension, height: dimension, interpolation: img.Interpolation.average);
      for (final quality in [84, 76, 68, 60, 52, 44]) {
        final encoded = Uint8List.fromList(img.encodeJpg(resized, quality: quality));
        if (encoded.length <= maxOutputBytes) return encoded;
      }
      dimension = (dimension * .85).round();
    }
    throw const FormatException('کاهش حجم عکس به کمتر از ۲۰۰ کیلوبایت ممکن نشد.');
  }
}
