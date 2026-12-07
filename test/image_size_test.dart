import 'dart:typed_data';

import 'package:fluenca_reader/src/services/image_size.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads a JPEG frame size after other segments', () {
    final bytes = Uint8List.fromList([
      0xff, 0xd8, //
      0xff, 0xe0, 0x00, 0x04, 0x00, 0x00, //
      0xff, 0xc2, 0x00, 0x0b, 0x08, 0x01, 0x2c, 0x00, 0xc8, 0x01, 0, 0, 0,
    ]);

    expect(readImageSize(bytes), (width: 200, height: 300));
  });

  test('swaps the JPEG size when EXIF rotates the image', () {
    final bytes = Uint8List.fromList([
      0xff, 0xd8, //
      0xff, 0xe1, 0x00, 0x22, 0x45, 0x78, 0x69, 0x66, 0, 0, // Exif
      0x4d, 0x4d, 0x00, 0x2a, 0, 0, 0, 8, // big-endian TIFF header
      0x00, 0x01, 0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, 6, 0, 0, 0, 0, 0, 0, //
      0xff, 0xc0, 0x00, 0x0b, 0x08, 0x01, 0x2c, 0x00, 0xc8, 0x01, 0, 0, 0,
    ]);

    expect(readImageSize(bytes), (width: 300, height: 200));
  });

  test('reads GIF and extended WebP sizes', () {
    final gif = Uint8List.fromList([...'GIF89a'.codeUnits, 5, 0, 7, 0, 0, 0]);
    final webp = Uint8List.fromList([
      ...'RIFF'.codeUnits, 0, 0, 0, 0, ...'WEBPVP8X'.codeUnits, //
      10, 0, 0, 0, 0, 0, 0, 0, 0x8f, 0x01, 0x00, 0x57, 0x02, 0x00,
    ]);

    expect(readImageSize(gif), (width: 5, height: 7));
    expect(readImageSize(webp), (width: 400, height: 600));
  });

  test('returns null for unsupported or truncated data', () {
    expect(readImageSize(Uint8List(0)), isNull);
    expect(readImageSize(Uint8List.fromList('<svg></svg> '.codeUnits)), isNull);
    expect(
      readImageSize(
        Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 0, 0, 0, 0, 0, 0, 0, 0]),
      ),
      isNull,
    );
  });
}
