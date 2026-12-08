import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;

import '../models/ebook.dart';
import 'epub_service.dart';
import 'mobi_service.dart';
import 'pdf_metadata_reader.dart';

/// What the library shows about a book.
class BookMetadata {
  const BookMetadata({this.title, this.author, this.cover});

  final String? title;
  final String? author;
  final File? cover;
}

/// Reads titles and covers from books, and keeps them in a hidden folder next
/// to the books because reading them means parsing the whole file.
class BookMetadataService {
  const BookMetadataService();

  static const folderName = '.metadata';

  /// Increase to read all books again after the parsers have improved.
  static const _version = 1;

  Future<BookMetadata> load(Ebook book) async {
    return await _readCache(book) ?? await _extract(book);
  }

  Future<void> remove(Ebook book) async {
    for (final extension in ['json', 'cover', 'pages']) {
      final file = fileFor(book, extension);
      if (await file.exists()) await file.delete();
    }
  }

  Future<BookMetadata?> _readCache(Ebook book) async {
    try {
      final data = jsonDecode(await _dataFile(book).readAsString());
      if (data is! Map || data['version'] != _version) return null;
      return BookMetadata(
        title: data['title'] as String?,
        author: data['author'] as String?,
        cover: data['hasCover'] == true ? _coverFile(book) : null,
      );
    } on Object {
      // Missing or damaged: read the book again.
      return null;
    }
  }

  Future<BookMetadata> _extract(Ebook book) async {
    var content = (
      title: null as String?,
      author: null as String?,
      cover: null as Uint8List?,
    );
    try {
      content = switch (book.type) {
        EbookType.epub => _describe(
          await const EpubService().parseFile(book.file.path),
        ),
        EbookType.mobi => _describe(
          await const MobiService().parseFile(book.file.path),
        ),
        EbookType.pdf => await const PdfMetadataReader().read(book.file.path),
      };
    } on Object catch (error) {
      // Opening the book explains the problem. Here the file name will do.
      debugPrint('读取 ${book.type.name} 的书名和封面失败：$error');
    }

    final cover = content.cover;
    final metadata = BookMetadata(
      title: content.title,
      author: content.author,
      cover: cover == null ? null : _coverFile(book),
    );
    try {
      await _dataFile(book).parent.create(recursive: true);
      if (cover != null) await _coverFile(book).writeAsBytes(cover);
      await _dataFile(book).writeAsString(
        jsonEncode({
          'version': _version,
          'title': metadata.title,
          'author': metadata.author,
          'hasCover': cover != null,
        }),
      );
    } on FileSystemException {
      return BookMetadata(title: metadata.title, author: metadata.author);
    }
    return metadata;
  }

  static ({String? title, String? author, Uint8List? cover}) _describe(
    ReflowableBook book,
  ) => (title: book.title, author: book.author, cover: book.cover?.bytes);

  File _dataFile(Ebook book) => fileFor(book, 'json');
  File _coverFile(Ebook book) => fileFor(book, 'cover');

  static File fileFor(Ebook book, String extension) => File(
    path.join(book.file.parent.path, folderName, '${book.fileName}.$extension'),
  );
}
