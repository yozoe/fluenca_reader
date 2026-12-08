import 'dart:io';

import 'package:archive/archive.dart';
import 'package:fluenca_reader/src/models/ebook.dart';
import 'package:fluenca_reader/src/services/book_metadata_service.dart';
import 'package:fluenca_reader/src/services/ebook_library_service.dart';
import 'package:fluenca_reader/src/services/image_size.dart';
import 'package:fluenca_reader/src/services/pdf_metadata_reader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

import 'pdf_fixture.dart';

void main() {
  setUpPdfium();
  late Directory directory;
  const service = BookMetadataService();

  setUp(() => directory = Directory.systemTemp.createTempSync('metadata'));
  tearDown(() => directory.deleteSync(recursive: true));

  // The header of a 2 x 3 GIF is all that is needed.
  final gif = [...'GIF89a'.codeUnits, 2, 0, 3, 0, 0, 0, 0, 0x3b];

  Ebook writeEpub(String manifestCover, {String meta = ''}) {
    final archive = Archive()
      ..addFile(
        ArchiveFile.string(
          'META-INF/container.xml',
          '<container><rootfiles><rootfile full-path="OPS/book.opf"/>'
              '</rootfiles></container>',
        ),
      )
      ..addFile(
        ArchiveFile.string(
          'OPS/book.opf',
          '<package xmlns:dc="http://purl.org/dc/elements/1.1/">'
              '<metadata><dc:title>Real title</dc:title>'
              '<dc:creator>Real author</dc:creator>$meta</metadata>'
              '<manifest>$manifestCover<item id="c" href="c.xhtml" '
              'media-type="application/xhtml+xml"/></manifest>'
              '<spine><itemref idref="c"/></spine></package>',
        ),
      )
      ..addFile(
        ArchiveFile.string('OPS/c.xhtml', '<html><body>Text</body></html>'),
      )
      ..addFile(ArchiveFile.bytes('OPS/img/front.gif', gif));
    final file = File(path.join(directory.path, 'file-name.epub'))
      ..writeAsBytesSync(ZipEncoder().encode(archive));
    return Ebook(file: file, type: EbookType.epub);
  }

  for (final (version, item, meta) in [
    (
      'EPUB 3',
      '<item id="i" href="img/front.gif" media-type="image/gif" '
          'properties="cover-image"/>',
      '',
    ),
    (
      'EPUB 2',
      '<item id="i" href="img/front.gif" media-type="image/gif"/>',
      '<meta name="cover" content="i"/>',
    ),
  ]) {
    test('reads and keeps the title and cover of an $version book', () async {
      final book = writeEpub(item, meta: meta);
      final metadata = await service.load(book);
      expect(metadata.title, 'Real title');
      expect(metadata.author, 'Real author');
      expect(metadata.cover!.readAsBytesSync(), gif);

      // The second time, the book itself is no longer needed.
      book.file.writeAsStringSync('damaged');
      expect((await service.load(book)).title, 'Real title');

      final library = EbookLibraryService(libraryDirectory: directory);
      expect(await library.loadBooks(), hasLength(1));

      await service.remove(book);
      expect(metadata.cover!.existsSync(), isFalse);
      expect((await service.load(book)).title, isNull);
    });
  }

  test('reads the title of a PDF and draws its first page', () async {
    final file = File(path.join(directory.path, 'file-name.pdf'))
      ..writeAsStringSync(buildPdf(title: 'Real title', author: 'Real author'));
    final book = Ebook(file: file, type: EbookType.pdf);
    final metadata = await service.load(book);
    expect(metadata.title, 'Real title');
    expect(metadata.author, 'Real author');
    final size = readImageSize(metadata.cover!.readAsBytesSync())!;
    expect((size.width, size.height), (480, 720));

    file.writeAsStringSync('damaged');
    expect((await service.load(book)).title, 'Real title');
    await service.remove(book);
    expect((await service.load(book)).title, isNull);
  });

  test('ignores PDF titles that are file names', () {
    for (final title in ['', 'Untitled', 'Microsoft Word - a', 'book.indd']) {
      expect(PdfMetadataReader.isUsefulTitle(title), isFalse, reason: title);
    }
    expect(PdfMetadataReader.isUsefulTitle('Boule de Suif'), isTrue);
  });
}
