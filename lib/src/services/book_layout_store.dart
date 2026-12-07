import 'dart:io';

import '../models/ebook.dart';
import '../reader/book_layout.dart';
import 'book_metadata_service.dart';

/// Keeps the latest page layout of each book.
class BookLayoutStore {
  const BookLayoutStore();

  Future<BookLayout?> load(Ebook book) async {
    try {
      return BookLayout.fromBytes(await _file(book).readAsBytes());
    } on FileSystemException {
      return null;
    }
  }

  Future<void> save(Ebook book, BookLayout layout) async {
    final file = _file(book);
    await file.parent.create(recursive: true);
    // An interrupted write must not leave half a layout behind.
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsBytes(layout.toBytes());
    await temporary.rename(file.path);
  }

  File _file(Ebook book) => BookMetadataService.fileFor(book, 'pages');
}
