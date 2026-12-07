import 'dart:io';
import 'dart:typed_data';

import 'package:fluenca_reader/src/models/ebook.dart';
import 'package:fluenca_reader/src/reader/book_layout.dart';
import 'package:fluenca_reader/src/reader/content_paginator.dart';
import 'package:fluenca_reader/src/reader/content_parser.dart';
import 'package:fluenca_reader/src/services/book_layout_store.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final blocks = [
    for (final (index, html) in [
      '<h2>One</h2><p>${'Long text. ' * 300}</p><hr><p>End</p>',
      '',
      '<p>${'More text. ' * 100}</p>',
    ].indexed)
      parseChapterContent(
        ReflowableChapter(title: 'Title', html: html, order: index),
        const {},
      ).blocks,
  ];
  final paginator = ContentPaginator(
    pageSize: const Size(300, 400),
    titleStyle: const TextStyle(fontSize: 24),
    bodyStyle: const TextStyle(fontSize: 16, height: 1.5),
    textDirection: TextDirection.ltr,
  );
  final chapters = [
    for (final (index, chapter) in blocks.indexed)
      paginator.paginateChapter(
        chapterIndex: index,
        title: 'Title',
        blocks: chapter,
      ),
  ];
  final layout = BookLayout.fromPages(
    key: 'settings 字',
    tocPages: const [0, 3],
    chapters: chapters,
    blocks: blocks,
  );

  List<Object> describe(List<ReaderPage> pages) => [
    for (final page in pages) ...[
      (page.chapterIndex, page.startOffset, page.showsTitle),
      for (final item in page.items)
        (item.block, item.spacingBefore, item.size, item.start, item.end),
    ],
  ];

  test('restores exactly the pages that were stored', () {
    final restored = BookLayout.fromBytes(layout.toBytes())!;
    expect(restored.key, 'settings 字');
    expect(restored.tocPages, [0, 3]);
    expect(
      restored.pageCount,
      chapters.fold<int>(0, (sum, pages) => sum + pages.length),
    );
    for (final (index, pages) in chapters.indexed) {
      expect(restored.matches(index, blocks[index]), isTrue);
      expect(describe(restored.pagesOf(index, blocks[index])), describe(pages));
      expect(restored.chapterOfPage(restored.chapterStarts[index]), index);
      expect(
        restored.chapterOfPage(restored.chapterStarts[index + 1] - 1),
        index,
      );
    }
    expect(restored.matches(0, blocks[2]), isFalse);
  });

  test('rejects damaged data', () {
    final bytes = layout.toBytes();
    expect(BookLayout.fromBytes(Uint8List(0)), isNull);
    expect(BookLayout.fromBytes(bytes.sublist(0, bytes.length - 8)), isNull);
    expect(BookLayout.fromBytes(bytes.sublist(0, 13)), isNull);
  });

  test('stores layouts next to the book', () async {
    final directory = Directory.systemTemp.createTempSync('layout');
    addTearDown(() => directory.deleteSync(recursive: true));
    final book = Ebook(
      file: File('${directory.path}/book.epub'),
      type: EbookType.epub,
    );
    const store = BookLayoutStore();
    expect(await store.load(book), isNull);
    await store.save(book, layout);
    expect((await store.load(book))!.pageCount, layout.pageCount);
  });
}
