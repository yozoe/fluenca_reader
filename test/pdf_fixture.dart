import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';

/// Lets tests use the PDFium library that `flutter test` has built.
void setUpPdfium() {
  final (folder, name) = switch (Platform.operatingSystem) {
    'macos' => ('macos', 'libpdfium.dylib'),
    'windows' => ('windows', 'pdfium.dll'),
    _ => ('linux', 'libpdfium.so'),
  };
  Pdfrx.pdfiumModulePath =
      '${Directory.current.path}/build/native_assets/$folder/$name';
  TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => Directory.systemTemp.path,
      );
  Pdfrx.cacheDirectoryPath = Directory.systemTemp.path;
}

/// A PDF with a line of text on each page, and a bookmark for each in
/// [bookmarks], which maps titles to pages.
String buildPdf({
  int pages = 6,
  String? title,
  String? author,
  Map<String, int> bookmarks = const {},
}) {
  final firstPage = 5;
  final firstBookmark = firstPage + pages * 2;
  final objects = <int, String>{
    1: '<< /Type /Catalog /Pages 2 0 R /Outlines 4 0 R >>',
    2:
        '<< /Type /Pages /Count $pages /Kids '
        '[${[for (var i = 0; i < pages; i++) '${firstPage + i * 2} 0 R'].join(' ')}] >>',
    3: '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    4: bookmarks.isEmpty
        ? '<< /Type /Outlines /Count 0 >>'
        : '<< /Type /Outlines /Count ${bookmarks.length} '
              '/First $firstBookmark 0 R '
              '/Last ${firstBookmark + bookmarks.length - 1} 0 R >>',
  };
  for (var i = 0; i < pages; i++) {
    final text = 'BT /F1 40 Tf 40 500 Td (Wonderful page ${i + 1}) Tj ET';
    final id = firstPage + i * 2;
    objects[id] =
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 600] '
        '/Resources << /Font << /F1 3 0 R >> >> /Contents ${id + 1} 0 R >>';
    objects[id + 1] = '<< /Length ${text.length} >>\nstream\n$text\nendstream';
  }
  for (final (index, MapEntry(:key, :value)) in bookmarks.entries.indexed) {
    final id = firstBookmark + index;
    objects[id] =
        '<< /Title ($key) /Parent 4 0 R '
        '/Dest [${firstPage + (value - 1) * 2} 0 R /XYZ 0 600 0] '
        '${index > 0 ? '/Prev ${id - 1} 0 R ' : ''}'
        '${index < bookmarks.length - 1 ? '/Next ${id + 1} 0 R ' : ''}>>';
  }
  final info = firstBookmark + bookmarks.length;
  objects[info] =
      '<< ${title == null ? '' : '/Title ($title) '}'
      '${author == null ? '' : '/Author ($author) '}>>';

  final buffer = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  for (final MapEntry(:key, :value) in objects.entries) {
    offsets.add(buffer.length);
    buffer.write('$key 0 obj\n$value\nendobj\n');
  }
  final start = buffer.length;
  buffer
    ..write('xref\n0 ${offsets.length + 1}\n0000000000 65535 f \n')
    ..writeAll([
      for (final offset in offsets) '${'$offset'.padLeft(10, '0')} 00000 n \n',
    ])
    ..write(
      'trailer\n<< /Size ${offsets.length + 1} /Root 1 0 R /Info $info 0 R >>\n'
      'startxref\n$start\n%%EOF\n',
    );
  return buffer.toString();
}
