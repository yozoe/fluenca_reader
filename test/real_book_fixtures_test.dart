import 'dart:convert';
import 'dart:io';

import 'package:fluenca_reader/src/models/ebook.dart';
import 'package:fluenca_reader/src/reader/content_parser.dart';
import 'package:fluenca_reader/src/services/ebook_library_service.dart';
import 'package:fluenca_reader/src/services/epub_service.dart';
import 'package:fluenca_reader/src/services/mobi_service.dart';
import 'package:flutter_test/flutter_test.dart';

const fixtureDirectory = 'test/fixtures/books';

void main() {
  final pdf = File('$fixtureDirectory/Jane+Eyre.pdf');
  final epub = File(
    '$fixtureDirectory/Harry Potter and the Goblet of - J.K. Rowling.epub',
  );
  final stories = File('$fixtureDirectory/pg3090-images-3.epub');
  final storiesMobi = File('$fixtureDirectory/pg3090-images.mobi');
  final mobi = File('$fixtureDirectory/Call+Me+by+Your+Name.mobi');

  test('recognizes the real PDF fixture', () async {
    final header = await pdf
        .openRead(0, 5)
        .fold<List<int>>(<int>[], (bytes, chunk) => bytes..addAll(chunk));

    expect(utf8.decode(header), '%PDF-');
    expect(EbookLibraryService.typeForPath(pdf.path), EbookType.pdf);
  }, skip: _skipWhenMissing(pdf));

  test(
    'parses the real EPUB fixture off the UI isolate',
    () async {
      final book = await const EpubService().parseFile(epub.path);

      expect(book.title, isNotEmpty);
      expect(book.chapters, isNotEmpty);
      expect(book.chapters.every((chapter) => chapter.html.isNotEmpty), isTrue);
    },
    skip: _skipWhenMissing(epub),
    timeout: const Timeout(Duration(minutes: 1)),
  );

  test(
    'finds every contents entry of a book with several stories per file',
    () async {
      final book = await const EpubService().parseFile(stories.path);
      final contents = [
        for (final chapter in book.chapters)
          parseChapterContent(chapter, book.images),
      ];

      expect(book.toc.length, greaterThan(book.chapters.length));
      for (final entry in book.toc) {
        final anchors = contents[entry.chapterIndex].anchors;
        final isDisplayedTitle =
            book.chapters[entry.chapterIndex].showsTitle &&
            book.chapters[entry.chapterIndex].title == entry.title;
        expect(
          entry.anchor == null ||
              isDisplayedTitle ||
              anchors.containsKey(entry.anchor),
          isTrue,
          reason: '${entry.title} (#${entry.anchor})',
        );
      }
    },
    skip: _skipWhenMissing(stories),
    timeout: const Timeout(Duration(minutes: 1)),
  );

  test(
    'reads the same contents from the MOBI edition of the stories',
    () async {
      final epubBook = await const EpubService().parseFile(stories.path);
      final book = await const MobiService().parseFile(storiesMobi.path);

      expect(
        book.toc.map((entry) => entry.title),
        epubBook.toc.map((entry) => entry.title),
      );
      expect(book.images, hasLength(epubBook.images.length));
    },
    skip: stories.existsSync()
        ? _skipWhenMissing(storiesMobi)
        : _skipWhenMissing(stories),
    timeout: const Timeout(Duration(minutes: 1)),
  );

  test(
    'parses the real MOBI fixture off the UI isolate',
    () async {
      final book = await const MobiService().parseFile(mobi.path);

      expect(EbookLibraryService.typeForPath(mobi.path), EbookType.mobi);
      expect(book.title, startsWith('Call Me by Your Name'));
      expect(book.author, contains('André'));
      expect(book.chapters, isNotEmpty);
      expect(book.chapters.every((chapter) => chapter.html.isNotEmpty), isTrue);
    },
    skip: _skipWhenMissing(mobi),
    timeout: const Timeout(Duration(minutes: 1)),
  );
}

Object _skipWhenMissing(File file) {
  return file.existsSync() ? false : '本地测试文件不存在：${file.path}';
}
