import 'dart:ffi';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:ffi/ffi.dart';
import 'package:pdfium_dart/pdfium_dart.dart' as pdfium;
import 'package:pdfrx/pdfrx.dart';

/// Reads the title and author of a PDF, and draws its first page as a cover.
class PdfMetadataReader {
  const PdfMetadataReader();

  static const _coverWidth = 480.0;

  Future<({String? title, String? author, Uint8List? cover})> read(
    String path,
  ) async {
    await pdfrxFlutterInitialize();
    // Loads the first page only.
    final document = await PdfDocument.openFile(
      path,
      useProgressiveLoading: true,
    );
    try {
      final (title, author) = await document.useNativeDocumentHandle((address) {
        final library = pdfium.getPdfium(modulePath: Pdfrx.pdfiumModulePath);
        final handle = pdfium.FPDF_DOCUMENT.fromAddress(address);
        return (
          _readText(library, handle, 'Title'),
          _readText(library, handle, 'Author'),
        );
      });
      return (
        title: isUsefulTitle(title) ? title : null,
        author: author.isEmpty ? null : author,
        cover: await _drawCover(document.pages.first),
      );
    } finally {
      await document.dispose();
    }
  }

  /// Many programs fill in the name of the file that the PDF was made from.
  static bool isUsefulTitle(String title) =>
      title.isNotEmpty &&
      !RegExp(
        r'^(untitled|无标题|未命名)|^microsoft word - '
        r'|\.(docx?|pptx?|xlsx?|pdf|indd|qxd|tex|dvi|rtf|txt|html?)$',
        caseSensitive: false,
      ).hasMatch(title);

  static String _readText(
    pdfium.PDFium library,
    pdfium.FPDF_DOCUMENT document,
    String key,
  ) => using((arena) {
    final tag = key.toNativeUtf8(allocator: arena).cast<Char>();
    final size = library.FPDF_GetMetaText(document, tag, nullptr, 0);
    // UTF-16 with a terminating zero.
    if (size <= 2) return '';
    final buffer = arena<Uint16>((size + 1) ~/ 2);
    library.FPDF_GetMetaText(document, tag, buffer.cast(), size);
    return String.fromCharCodes(
      buffer.asTypedList(size ~/ 2 - 1),
    ).replaceAll(RegExp(r'[\s\x00-\x1f]+'), ' ').trim();
  });

  static Future<Uint8List?> _drawCover(PdfPage page) async {
    // Keep absurdly tall pages within reason.
    final scale = math.min(
      _coverWidth / page.width,
      _coverWidth * 3 / page.height,
    );
    final rendered = await page.render(
      fullWidth: page.width * scale,
      fullHeight: page.height * scale,
      backgroundColor: 0xFFFFFFFF,
    );
    if (rendered == null) return null;
    try {
      final image = await rendered.createImage();
      try {
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        return png?.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    } finally {
      rendered.dispose();
    }
  }
}
